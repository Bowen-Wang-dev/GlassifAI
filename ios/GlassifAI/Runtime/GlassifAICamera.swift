@preconcurrency import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import os

@MainActor
final class GlassifAICamera: NSObject, ObservableObject {
  @Published private(set) var isRunning = false

  let captureSession = AVCaptureSession()
  let expandedPreview = ExpandedCameraPreview.Feed()
  var onVisionJPEG: ((Data, UUID, UUID?) -> Void)?
  private let frameID = OSAllocatedUnfairLock<UUID?>(initialState: nil)
  nonisolated var captureGeneration: UUID? { frameID.withLock { $0 } }

  private let sessionQueue = DispatchQueue(label: "ai.glassifai.camera.session")
  private let outputQueue = DispatchQueue(label: "ai.glassifai.camera.frames")
  private let ciContext = CIContext()
  private var configured = false
  private var lastVisionFrame = Date.distantPast

  func start(id: UUID, isCurrent: () -> Bool) async -> String? {
    let authorized = await requestPermission()
    guard isCurrent() else { return nil }
    guard authorized else {
      return "Allow Camera access for Iris in iPhone Settings."
    }
    do {
      try await configureIfNeeded()
      guard isCurrent() else { return nil }
      lastVisionFrame = .distantPast
      frameID.withLock { $0 = id }
      expandedPreview.setEnabled(true)
      isRunning = await withCheckedContinuation { continuation in
        sessionQueue.async { [captureSession, frameID] in
          guard frameID.withLock({ $0 }) == id else {
            continuation.resume(returning: false)
            return
          }
          if !captureSession.isRunning { captureSession.startRunning() }
          continuation.resume(returning: captureSession.isRunning && !captureSession.isInterrupted)
        }
      }
      return isRunning ? nil : "The iPhone camera could not start."
    } catch {
      return "The iPhone camera could not start."
    }
  }

  func invalidateFrames() {
    frameID.withLock { $0 = nil }
    lastVisionFrame = .distantPast
    expandedPreview.setEnabled(false)
  }

  func stop() async -> String? {
    invalidateFrames()
    let stopped = await withCheckedContinuation { continuation in
      sessionQueue.async { [captureSession, outputQueue] in
        if captureSession.isRunning { captureSession.stopRunning() }
        let stopped = !captureSession.isRunning
        outputQueue.async { continuation.resume(returning: stopped) }
      }
    }
    isRunning = !stopped
    return stopped ? nil : "The iPhone camera has not stopped. Try turning it off again."
  }

  private func requestPermission() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
    default: return false
    }
  }

  private func configureIfNeeded() async throws {
    guard !configured else { return }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      sessionQueue.async { [weak self, captureSession, outputQueue] in
        guard let self else {
          continuation.resume(throwing: CameraError.unavailable)
          return
        }
        do {
          captureSession.beginConfiguration()
          defer { captureSession.commitConfiguration() }
          captureSession.sessionPreset = .high
          guard
            let device = AVCaptureDevice.default(
              .builtInWideAngleCamera, for: .video, position: .back)
          else {
            throw CameraError.unavailable
          }
          let input = try AVCaptureDeviceInput(device: device)
          guard captureSession.canAddInput(input) else { throw CameraError.unavailable }

          let output = AVCaptureVideoDataOutput()
          output.alwaysDiscardsLateVideoFrames = true
          output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
          ]
          output.setSampleBufferDelegate(self, queue: outputQueue)
          guard captureSession.canAddOutput(output) else { throw CameraError.unavailable }
          captureSession.addInput(input)
          captureSession.addOutput(output)
          if let connection = output.connection(with: .video),
            connection.isVideoRotationAngleSupported(90)
          {
            connection.videoRotationAngle = 90
          }
          continuation.resume()
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
    configured = true
  }
}

extension GlassifAICamera: AVCaptureVideoDataOutputSampleBufferDelegate {
  nonisolated func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let id = frameID.withLock({ $0 }) else { return }
    let diagnostics = VisionDiagnostics.currentSession
    VisionDiagnostics.record(
      .received, in: .phone, session: diagnostics, sample: .init(buffer: sampleBuffer))
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
      VisionDiagnostics.record(.missingBuffer, in: .phone, session: diagnostics)
      return
    }
    expandedPreview.enqueue(sampleBuffer)
    Task { @MainActor [weak self] in
      guard let self, self.frameID.withLock({ $0 }) == id else {
        VisionDiagnostics.record(.droppedBeforeProcessing, in: .phone, session: diagnostics)
        return
      }
      guard Date().timeIntervalSince(self.lastVisionFrame) >= 1 else {
        VisionDiagnostics.record(.jpegThrottled, in: .phone, session: diagnostics)
        return
      }
      self.lastVisionFrame = Date()
      let image = CIImage(cvPixelBuffer: pixelBuffer)
      guard let cgImage = self.ciContext.createCGImage(image, from: image.extent) else {
        VisionDiagnostics.record(.renderFailed, in: .phone, session: diagnostics)
        return
      }
      VisionDiagnostics.record(
        .rendered, in: .phone, session: diagnostics,
        sample: .init(width: cgImage.width, height: cgImage.height))
      guard let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.58) else {
        VisionDiagnostics.record(.jpegFailed, in: .phone, session: diagnostics)
        return
      }
      VisionDiagnostics.record(
        .jpegEncoded, in: .phone, session: diagnostics, sample: .init(bytes: jpeg.count))
      self.onVisionJPEG?(jpeg, id, diagnostics)
    }
  }
}

struct GlassifAICameraPreview: UIViewRepresentable {
  let session: AVCaptureSession

  func makeUIView(context: Context) -> PreviewView {
    let view = PreviewView()
    view.previewLayer.videoGravity = .resizeAspectFill
    return view
  }

  func updateUIView(_ uiView: PreviewView, context: Context) {
    if uiView.previewLayer.session !== session {
      uiView.previewLayer.session = session
    }
  }

  final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
  }
}

/// Draws from the camera's existing video data output so presenting the sheet
/// never moves or interrupts the thumbnail's native preview layer.
struct ExpandedCameraPreview: UIViewRepresentable {
  let feed: Feed

  func makeUIView(context: Context) -> PreviewView {
    let view = PreviewView()
    view.displayLayer.videoGravity = .resizeAspectFill
    return view
  }

  func updateUIView(_ uiView: PreviewView, context: Context) {
    uiView.setFeed(feed)
  }

  static func dismantleUIView(_ uiView: PreviewView, coordinator: ()) {
    uiView.setFeed(nil)
  }

  final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    private var feed: Feed?

    func setFeed(_ feed: Feed?) {
      guard self.feed !== feed else { return }
      let renderer = displayLayer.sampleBufferRenderer
      self.feed?.disconnect(renderer)
      self.feed = feed
      feed?.connect(renderer)
    }
  }

  final class Feed: Sendable {
    private struct State: Sendable {
      var renderer: AVSampleBufferVideoRenderer?
      var enabled = true
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func setEnabled(_ enabled: Bool) {
      state.withLock {
        $0.enabled = enabled
        if !enabled {
          $0.renderer?.flush(removingDisplayedImage: true, completionHandler: nil)
        }
      }
    }

    func connect(_ videoRenderer: AVSampleBufferVideoRenderer) {
      state.withLock { $0.renderer = videoRenderer }
    }

    func disconnect(_ videoRenderer: AVSampleBufferVideoRenderer) {
      state.withLock {
        if $0.renderer === videoRenderer { $0.renderer = nil }
      }
    }

    func enqueue(_ sampleBuffer: CMSampleBuffer) {
      // The buffer is rendered synchronously on the capture output queue.
      state.withLockUnchecked { state in
        guard state.enabled, let videoRenderer = state.renderer else { return }
        if videoRenderer.requiresFlushToResumeDecoding {
          videoRenderer.flush()
        }
        guard videoRenderer.isReadyForMoreMediaData else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(
          sampleBuffer, createIfNecessary: true),
          CFArrayGetCount(attachments) > 0,
          let first = CFArrayGetValueAtIndex(attachments, 0)
        {
          let sampleAttachments = Unmanaged<CFMutableDictionary>.fromOpaque(first)
            .takeUnretainedValue()
          CFDictionarySetValue(
            sampleAttachments,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        videoRenderer.enqueue(sampleBuffer)
      }
    }
  }
}

private enum CameraError: Error {
  case unavailable
}
