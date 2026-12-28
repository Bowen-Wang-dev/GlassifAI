import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import os

@MainActor
final class GlassifAICamera: NSObject, ObservableObject {
  @Published private(set) var isRunning = false
  @Published private(set) var errorMessage: String?

  let captureSession = AVCaptureSession()
  let expandedPreview = ExpandedCameraPreview.Feed()
  var onVisionJPEG: ((Data) -> Void)?

  private let sessionQueue = DispatchQueue(label: "ai.glassifai.camera.session")
  private let outputQueue = DispatchQueue(label: "ai.glassifai.camera.frames")
  private let ciContext = CIContext()
  private var configured = false
  private var lastVisionFrame = Date.distantPast

  func start() async {
    let authorized = await requestPermission()
    guard authorized else {
      errorMessage = "Camera access is required to let GlassifAI see with your iPhone."
      return
    }
    do {
      try await configureIfNeeded()
      await withCheckedContinuation { continuation in
        sessionQueue.async { [captureSession] in
          if !captureSession.isRunning { captureSession.startRunning() }
          continuation.resume()
        }
      }
      isRunning = true
      errorMessage = nil
    } catch {
      errorMessage = "The iPhone camera could not start."
    }
  }

  func stop() async {
    await withCheckedContinuation { continuation in
      sessionQueue.async { [captureSession] in
        if captureSession.isRunning { captureSession.stopRunning() }
        continuation.resume()
      }
    }
    isRunning = false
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
      sessionQueue.async { [weak self] in
        guard let self else {
          continuation.resume(throwing: CameraError.unavailable)
          return
        }
        do {
          self.captureSession.beginConfiguration()
          defer { self.captureSession.commitConfiguration() }
          self.captureSession.sessionPreset = .high
          guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.unavailable
          }
          let input = try AVCaptureDeviceInput(device: device)
          guard self.captureSession.canAddInput(input) else { throw CameraError.unavailable }
          self.captureSession.addInput(input)

          let output = AVCaptureVideoDataOutput()
          output.alwaysDiscardsLateVideoFrames = true
          output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
          ]
          output.setSampleBufferDelegate(self, queue: self.outputQueue)
          guard self.captureSession.canAddOutput(output) else { throw CameraError.unavailable }
          self.captureSession.addOutput(output)
          if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
          }
          self.configured = true
          continuation.resume()
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }
}

extension GlassifAICamera: AVCaptureVideoDataOutputSampleBufferDelegate {
  nonisolated func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    expandedPreview.enqueue(sampleBuffer)
    Task { @MainActor [weak self] in
      guard let self, Date().timeIntervalSince(self.lastVisionFrame) >= 1 else { return }
      self.lastVisionFrame = Date()
      let image = CIImage(cvPixelBuffer: pixelBuffer)
      guard let cgImage = self.ciContext.createCGImage(image, from: image.extent),
            let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.58) else { return }
      self.onVisionJPEG?(jpeg)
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
    private let renderer = OSAllocatedUnfairLock<AVSampleBufferVideoRenderer?>(initialState: nil)

    func connect(_ videoRenderer: AVSampleBufferVideoRenderer) {
      renderer.withLock { $0 = videoRenderer }
    }

    func disconnect(_ videoRenderer: AVSampleBufferVideoRenderer) {
      renderer.withLock {
        if $0 === videoRenderer { $0 = nil }
      }
    }

    func enqueue(_ sampleBuffer: CMSampleBuffer) {
      guard let videoRenderer = renderer.withLock({ $0 }) else { return }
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

private enum CameraError: Error {
  case unavailable
}
