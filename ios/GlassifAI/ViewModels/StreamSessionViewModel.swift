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

import MWDATCamera
import MWDATCore
import SwiftUI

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
  private(set) var frames = GlassesFramePipeline()
  private var inBackground = false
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
  var onVisionJPEG: ((Data, UUID, UUID?, Date) -> Void)?

  func invalidateFrames(inBackground: Bool) {
    self.inBackground = inBackground
    frames.invalidate(background: inBackground)
    clearFrames()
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
          self.frames.invalidate(background: self.inBackground, resetStream: true)
        }
        if state == .stopped, stream.state == .stopped {
          self.onCaptureFailure?(id, self.failureMessage)
          if self.onCaptureFailure == nil { self.stopSession() }
        }
      }
    }

    // Decode in callback order, independent of SwiftUI preview updates.
    let pipeline = frames
    videoFrameListenerToken = stream.videoFramePublisher.listen {
      [weak self, weak stream, weak pipeline] frame in
      pipeline?.submit(frame.sampleBuffer) { [weak self, weak stream] preview, jpeg, date, diagnostics in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true, stream.state == .streaming
        else {
          VisionDiagnostics.record(.droppedBeforeProcessing, in: .glasses, session: diagnostics)
          return
        }
        if let preview {
          self.currentVideoFrame = preview
          if !self.hasReceivedFirstFrame { self.hasReceivedFirstFrame = true }
        }
        if let jpeg { self.onVisionJPEG?(jpeg, id, diagnostics, date) }
      }
    }

    // Subscribe to streaming errors
    errorListenerToken = stream.errorPublisher.listen { [weak self, weak stream] error in
      Task { @MainActor [weak self, weak stream] in
        guard let self, let stream, self.camera?.stream === stream,
          self.captureID == id, self.isCaptureCurrent?() == true
        else { return }
        VisionDiagnostics.record(.streamError, in: .glasses, session: VisionDiagnostics.currentSession)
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
          case .paused:
            VisionDiagnostics.record(.sessionPaused, in: .glasses, session: VisionDiagnostics.currentSession)
          case .stopped:
            VisionDiagnostics.record(.sessionStopped, in: .glasses, session: VisionDiagnostics.currentSession)
            self.deviceSession = nil
            if let id = self.captureID { self.onCaptureFailure?(id, self.failureMessage) }
            return
          case .idle, .starting, .stopping:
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
    #if targetEnvironment(simulator)
    // DAT MockDeviceKit supplies raw pixel buffers from the test movie.
    let configuration = StreamConfiguration(
      videoCodec: .raw, resolution: selectedResolution, frameRate: 24)
    #else
    let frameRate = UInt(VisionPreferences.glassesFrameRate())
    let configuration = StreamConfiguration(
      videoCodec: .hvc1, resolution: selectedResolution, frameRate: frameRate)
    VisionDiagnostics.record(.requestedHEVC, in: .glasses, session: VisionDiagnostics.currentSession,
      sample: .init(requestedFPS: Int(frameRate)))
    #endif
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
    frames.invalidate(background: inBackground)
    frames = GlassesFramePipeline()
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
    let diagnostics = VisionDiagnostics.currentSession
    switch state {
    case .paused: VisionDiagnostics.record(.streamPaused, in: .glasses, session: diagnostics)
    case .stopped: VisionDiagnostics.record(.streamStopped, in: .glasses, session: diagnostics)
    case .streaming: VisionDiagnostics.record(.streaming, in: .glasses, session: diagnostics)
    default: break
    }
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
