// Copyright (c) Meta Platforms, Inc. and affiliates.
// All rights reserved.
//
// This source code is licensed under the license found in the
// LICENSE file in the root directory of this source tree.

//
// StreamSessionViewModel.swift
//
// Core view model demonstrating video streaming from Meta wearable devices using the DAT SDK.
// This class showcases the key streaming patterns: device selection, session management,
// video frame handling, photo capture, and error handling.
//

import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import MWDATCamera
import MWDATCore
import SwiftUI
import VideoToolbox

enum StreamingStatus {
  case streaming
  case waiting
  case stopped
}

enum StreamingMode {
  case glasses
  case iPhone
}

@MainActor
class StreamSessionViewModel: ObservableObject {
  @Published var currentVideoFrame: UIImage?
  @Published var hasReceivedFirstFrame: Bool = false
  @Published var streamingStatus: StreamingStatus = .stopped
  @Published var showError: Bool = false
  @Published var errorMessage: String = ""
  @Published var hasActiveDevice: Bool = false
  @Published var streamingMode: StreamingMode = .glasses
  @Published var selectedResolution: StreamingResolution = .high

  var isStreaming: Bool {
    streamingStatus != .stopped
  }

  var resolutionLabel: String {
    switch selectedResolution {
    case .low: return "360x640"
    case .medium: return "504x896"
    case .high: return "720x1280"
    @unknown default: return "Unknown"
    }
  }

  // Photo capture properties
  @Published var capturedPhoto: UIImage?
  @Published var showPhotoPreview: Bool = false

  @Published private(set) var cameraStreamState: StreamState?
  private var deviceSession: DeviceSession?
  private var camera: MWDATCamera.Camera?
  private var sessionTask: Task<Void, Never>?
  private var sessionErrorToken: AnyListenerToken?
  private var permissionRequest: UUID?
  // Listener tokens are used to manage DAT SDK event subscriptions
  private var stateListenerToken: AnyListenerToken?
  private var videoFrameListenerToken: AnyListenerToken?
  private var errorListenerToken: AnyListenerToken?
  private var photoDataListenerToken: AnyListenerToken?
  private let wearables: WearablesInterface?
  private let deviceSelector: AutoDeviceSelector?
  private var deviceMonitorTask: Task<Void, Never>?
  // CPU-based CIContext for rendering decoded pixel buffers in background
  private let cpuCIContext = CIContext(options: [.useSoftwareRenderer: true])
  // VideoDecoder for decompressing HEVC/H.264 frames in background
  private var videoDecoder = VideoDecoder()
  private var captureID: UUID?
  private var isCaptureCurrent: (() -> Bool)?
  private var stoppingCamera: MWDATCamera.Camera?
  var onCaptureFailure: ((UUID, String) -> Void)?
  var onStreamPaused: ((Bool, UUID) -> Void)?

  init(wearables: WearablesInterface?) {
    self.wearables = wearables

    if let wearables {
      // Let the SDK auto-select from available devices
      let selector = AutoDeviceSelector(wearables: wearables)
      self.deviceSelector = selector
      // Monitor device availability
      deviceMonitorTask = Task { @MainActor [weak self] in
        for await device in selector.activeDeviceStream() {
          guard let self else { return }
          self.hasActiveDevice = device != nil
          if device == nil, let id = self.captureID {
            self.onCaptureFailure?(
              id, "The glasses disconnected. Reconnect them and turn the camera on again.")
          }
        }
      }
    } else {
      self.deviceSelector = nil
    }

  }

  deinit {
    camera?.stop()
    deviceMonitorTask?.cancel()
    sessionTask?.cancel()
    deviceSession?.stop()
  }

  /// Latest glasses view, compressed at most once per second for the
  /// memory-only GlassifAI vision bridge.
  var onVisionJPEG: ((Data, UUID, UUID?) -> Void)?
  private var lastVisionFrameAt = Date.distantPast

  private func setupVideoDecoder(id: UUID) {
    let decoder = videoDecoder
    decoder.setFrameCallback { [weak self, weak decoder] decodedFrame in
      let diagnostics = VisionDiagnostics.currentSession
      VisionDiagnostics.record(.decoded, in: .glassesBackground, session: diagnostics)
      Task { @MainActor [weak self, weak decoder] in
        guard let self, let decoder, self.videoDecoder === decoder,
          self.captureID == id, self.isCaptureCurrent?() == true,
          self.camera?.stream.state == .streaming
        else {
          VisionDiagnostics.record(.droppedBeforeProcessing, in: .glassesBackground, session: diagnostics)
          return
        }
        self.renderBackgroundFrame(decodedFrame.pixelBuffer, diagnostics: diagnostics)
      }
    }
  }

  private func renderBackgroundFrame(_ pixelBuffer: CVPixelBuffer, diagnostics: UUID?) {
    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    guard let cgImage = cpuCIContext.createCGImage(ciImage, from: rect) else {
      VisionDiagnostics.record(.renderFailed, in: .glassesBackground, session: diagnostics)
      return
    }
    VisionDiagnostics.record(
      .rendered, in: .glassesBackground, session: diagnostics,
      sample: .init(width: cgImage.width, height: cgImage.height))
    emitVisionJPEG(UIImage(cgImage: cgImage), source: .glassesBackground, diagnostics: diagnostics)
  }

  private func emitVisionJPEG(
    _ image: UIImage, source: VisionDiagnostics.Source, diagnostics: UUID?
  ) {
    guard let id = captureID else { return }
    guard Date().timeIntervalSince(lastVisionFrameAt) >= 1 else {
      VisionDiagnostics.record(.jpegThrottled, in: source, session: diagnostics)
      return
    }
    guard let jpeg = image.jpegData(compressionQuality: 0.58) else {
      VisionDiagnostics.record(.jpegFailed, in: source, session: diagnostics)
      return
    }
    guard jpeg.count <= 1_500_000 else {
      VisionDiagnostics.record(.jpegOversize, in: source, session: diagnostics)
      return
    }
    lastVisionFrameAt = Date()
    VisionDiagnostics.record(.jpegEncoded, in: source, session: diagnostics, sample: .init(bytes: jpeg.count))
    onVisionJPEG?(jpeg, id, diagnostics)
  }

  /// Use the selected resolution the next time the camera starts.
  func updateResolution(_ resolution: StreamingResolution) {
    guard !isStreaming, deviceSelector != nil else { return }
    selectedResolution = resolution
    NSLog("[Stream] Resolution changed to %@", resolutionLabel)
  }

  private func attachListeners(to stream: MWDATCamera.Stream, id: UUID) {
    stateListenerToken = stream.statePublisher.listen { [weak self, weak stream] state in
      Task { @MainActor [weak self, weak stream] in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true
        else { return }
        guard stream.state == state else { return }
        self.updateStatusFromState(state)
        self.onStreamPaused?(state != .streaming, id)
        if state != .streaming {
          self.clearFrames()
          self.videoDecoder.invalidateSession()
          self.videoDecoder = VideoDecoder()
          self.setupVideoDecoder(id: id)
        }
        if state == .stopped, stream.state == .stopped {
          self.onCaptureFailure?(id, self.failureMessage)
          if self.onCaptureFailure == nil { self.stopSession() }
        }
      }
    }

    // Subscribe to video frames from the device camera
    // This callback fires whether the app is in the foreground or background,
    // enabling continuous streaming even when the screen is locked.
    videoFrameListenerToken = stream.videoFramePublisher.listen {
      [weak self, weak stream] videoFrame in
      let diagnostics = VisionDiagnostics.currentSession
      VisionDiagnostics.record(
        .received, in: .glasses, session: diagnostics, sample: .init(buffer: videoFrame.sampleBuffer))
      Task { @MainActor [weak self, weak stream] in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true, stream.state == .streaming
        else {
          VisionDiagnostics.record(.droppedBeforeProcessing, in: .glasses, session: diagnostics)
          return
        }
        let isInBackground = UIApplication.shared.applicationState == .background
        let source: VisionDiagnostics.Source = isInBackground ? .glassesBackground : .glassesForeground
        VisionDiagnostics.record(.received, in: source, session: diagnostics)

        if !isInBackground {
          if let image = videoFrame.makeUIImage() {
            VisionDiagnostics.record(
              .rendered, in: source, session: diagnostics,
              sample: .init(width: image.cgImage?.width, height: image.cgImage?.height))
            self.currentVideoFrame = image
            self.emitVisionJPEG(image, source: source, diagnostics: diagnostics)
            if !self.hasReceivedFirstFrame {
              self.hasReceivedFirstFrame = true
            }
          } else {
            VisionDiagnostics.record(.renderFailed, in: source, session: diagnostics)
          }
        } else {
          // In background: makeUIImage() uses VideoToolbox GPU rendering which iOS suspends.
          // Instead, use our VideoDecoder (VTDecompressionSession) to decode compressed
          // frames into pixel buffers, then convert via CPU CIContext.
          let sampleBuffer = videoFrame.sampleBuffer
          let hasCompressedData = CMSampleBufferGetDataBuffer(sampleBuffer) != nil

          if hasCompressedData {
            // Compressed frame (HEVC/H.264) - decode via VTDecompressionSession
            VisionDiagnostics.record(.decodeSubmitted, in: source, session: diagnostics)
            do {
              try self.videoDecoder.decode(sampleBuffer)
            } catch {
              VisionDiagnostics.record(.decodeFailed, in: source, session: diagnostics)
            }
          } else if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            self.renderBackgroundFrame(pixelBuffer, diagnostics: diagnostics)
            self.videoDecoder.invalidateSession()
          } else {
            VisionDiagnostics.record(.missingBuffer, in: source, session: diagnostics)
          }
        }
      }
    }

    // Subscribe to streaming errors
    errorListenerToken = stream.errorPublisher.listen { [weak self, weak stream] error in
      Task { @MainActor [weak self, weak stream] in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true
        else { return }
        // One voice: glasses-state conditions render as placeholder text on
        // the call screen, never as alert dialogs. Sleeping/absent glasses are
        // a plain wait; everything else maps to a typed issue.
        switch error {
        case .deviceNotConnected, .deviceNotFound:
          self.glassesIssue = nil
        case .hingesClosed:
          self.glassesIssue = .hingesClosed
        case .permissionDenied:
          self.glassesIssue = .permissionNeeded
        case .localNetworkPermissionDenied:
          self.glassesIssue = .localNetworkPermissionNeeded
        default:
          self.glassesIssue = .reconnecting
        }
        self.onCaptureFailure?(id, self.failureMessage)
      }
    }

    // Subscribe to photo capture events
    photoDataListenerToken = stream.photoDataPublisher.listen {
      [weak self, weak stream] photoData in
      Task { @MainActor [weak self, weak stream] in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true
        else { return }
        guard let uiImage = UIImage(data: photoData.data) else { return }
        self.capturedPhoto = uiImage
        self.showPhotoPreview = true
      }
    }
  }

  /// Glasses-state conditions the call screen's placeholder can name --
  /// the app's own voice, replacing the sample's alert dialogs.
  enum GlassesIssue: Equatable {
    case sdkUnavailable
    case permissionNeeded
    case localNetworkPermissionNeeded
    case glassesUpdateNeeded
    case hingesClosed
    case reconnecting
  }

  @Published var glassesIssue: GlassesIssue?

  private var failureMessage: String {
    switch glassesIssue {
    case .sdkUnavailable: "Glasses support is unavailable on this device."
    case .permissionNeeded: "Allow camera access in the Meta AI app and try again."
    case .localNetworkPermissionNeeded: "Allow Local Network access in iPhone Settings."
    case .glassesUpdateNeeded: "Check for glasses updates in the Meta AI app."
    case .hingesClosed: "Open the glasses and try again."
    case .reconnecting, nil:
      "The glasses camera is unavailable. Make sure the glasses are connected and try again."
    }
  }

  func handleStartStreaming() async {
    if await startCapture(id: UUID(), isCurrent: { true }) != nil { stopSession() }
  }

  func startCapture(id: UUID, isCurrent: @escaping () -> Bool) async -> String? {
    guard captureID == nil, stoppingCamera == nil, permissionRequest == nil else {
      return "The glasses camera is busy. Try again."
    }
    glassesIssue = nil
    guard let wearables else {
      glassesIssue = .sdkUnavailable
      return failureMessage
    }
    let request = UUID()
    permissionRequest = request
    defer {
      if permissionRequest == request { permissionRequest = nil }
    }

    do {
      var status = try await wearables.checkPermissionStatus(.camera)
      guard permissionRequest == request, isCurrent(), !Task.isCancelled else { return nil }
      if status != .granted {
        status = try await wearables.requestPermission(.camera)
        guard permissionRequest == request, isCurrent(), !Task.isCancelled else { return nil }
      }
      guard status == .granted else {
        glassesIssue = .permissionNeeded
        return failureMessage
      }
    } catch {
      guard permissionRequest == request, isCurrent(), !Task.isCancelled else { return nil }
      return "Glasses camera permission could not be checked: \(error.localizedDescription)"
    }

    captureID = id
    isCaptureCurrent = isCurrent
    setupVideoDecoder(id: id)
    if deviceSession == nil { startSession() }
    if let session = deviceSession, session.state == .started { startCamera(on: session) }
    let deadline = ContinuousClock.now + .seconds(12)
    while isCurrent(), captureID == id, ContinuousClock.now < deadline {
      if camera?.stream.state == .streaming { return nil }
      if deviceSession == nil || glassesIssue != nil { return failureMessage }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return isCurrent() ? failureMessage : nil
  }

  private func startSession() {
    guard let wearables, let deviceSelector, deviceSession == nil else { return }
    do throws(DeviceSessionError) {
      let session = try wearables.createSession(deviceSelector: deviceSelector)
      deviceSession = session
      streamingStatus = .waiting
      let states = session.stateStream()
      sessionTask = Task { @MainActor [weak self, weak session] in
        for await state in states {
          guard let self, let session, self.deviceSession === session else { return }
          switch state {
          case .started:
            self.startCamera(on: session)
          case .stopped:
            self.deviceSession = nil
            if let id = self.captureID { self.onCaptureFailure?(id, self.failureMessage) }
            return
          case .idle, .starting, .paused, .stopping:
            continue
          }
        }
      }
      sessionErrorToken = session.errorPublisher.listen { [weak self, weak session] error in
        Task { @MainActor [weak self, weak session] in
          guard let self, let session, self.deviceSession === session else { return }
          self.handleSessionError(error)
        }
      }
      try session.start()
    } catch {
      handleSessionError(error)
    }
  }

  private func startCamera(on session: DeviceSession) {
    guard camera == nil, let id = captureID, isCaptureCurrent?() == true else { return }
    let configuration = StreamConfiguration(
      videoCodec: .raw, resolution: selectedResolution, frameRate: 24)
    do {
      guard let camera = try session.addCamera(config: configuration) else {
        glassesIssue = .reconnecting
        onCaptureFailure?(id, failureMessage)
        return
      }
      self.camera = camera
      attachListeners(to: camera.stream, id: id)
      camera.stream.start()
    } catch {
      handleSessionError(error)
    }
  }

  private func handleSessionError(_ error: DeviceSessionError) {
    NSLog("[Stream] Glasses session failed: %@", error.description)
    switch error {
    case .noEligibleDevice, .deviceNotWorn:
      glassesIssue = nil
    case .datAppOnTheGlassesUpdateRequired, .insufficientSDKVersion, .dwaOutOfStuRange:
      glassesIssue = .glassesUpdateNeeded
    default:
      glassesIssue = .reconnecting
    }
    if let id = captureID { onCaptureFailure?(id, failureMessage) }
    deviceSession?.stop()
    deviceSession = nil
  }

  private func clearFrames() {
    currentVideoFrame = nil
    capturedPhoto = nil
    showPhotoPreview = false
    hasReceivedFirstFrame = false
    lastVisionFrameAt = .distantPast
  }

  private func detachCamera() {
    permissionRequest = nil
    captureID = nil
    isCaptureCurrent = nil
    stateListenerToken = nil
    videoFrameListenerToken = nil
    errorListenerToken = nil
    photoDataListenerToken = nil
    if let camera {
      stoppingCamera = camera
      camera.stop()
      self.camera = nil
    }
    cameraStreamState = nil
    clearFrames()
    videoDecoder.invalidateSession()
    videoDecoder = VideoDecoder()
  }

  func stopCapture() async -> String? {
    detachCamera()
    guard let camera = stoppingCamera else {
      streamingStatus = .stopped
      return nil
    }
    let deadline = ContinuousClock.now + .seconds(6)
    while camera.state != .stopped, ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(50))
    }
    guard camera.state == .stopped else {
      return "The glasses camera has not stopped. Try turning it off again."
    }
    stoppingCamera = nil
    streamingStatus = .stopped
    return nil
  }

  func stopSession() {
    detachCamera()
    sessionTask?.cancel()
    sessionTask = nil
    sessionErrorToken = nil
    deviceSession?.stop()
    deviceSession = nil
    if stoppingCamera?.state == .stopped { stoppingCamera = nil }
    streamingStatus = .stopped
  }

  func dismissError() {
    showError = false
    errorMessage = ""
  }

  func capturePhoto() {
    camera?.stream.capturePhoto(format: .jpeg)
  }

  func dismissPhotoPreview() {
    showPhotoPreview = false
    capturedPhoto = nil
  }

  private func updateStatusFromState(_ state: StreamState) {
    NSLog("[GlassifAI] glasses stream state: %@", String(describing: state))
    cameraStreamState = state
    switch state {
    case .stopped:
      currentVideoFrame = nil
      streamingStatus = .stopped
    case .waitingForDevice, .starting, .stopping, .paused:
      streamingStatus = .waiting
    case .streaming:
      streamingStatus = .streaming
      glassesIssue = nil
    }
  }

}
