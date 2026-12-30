import AVFoundation
import Combine
import MWDATCore
import SwiftUI
import UIKit

struct StreamSessionView: View {
  private let wearablesViewModel: WearablesViewModel?
  @StateObject private var viewModel: StreamSessionViewModel
  @StateObject private var voice = GlassifAIRealtimeSession()
  @StateObject private var camera = GlassifAICamera()
  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.iPhoneCamera
    .rawValue
  @State private var cameraControls = CameraControls()
  @State private var glassesRegistered = false
  @State private var gestures = GlassesGestureInterpreter()
  @Environment(\.scenePhase) private var scenePhase

  private var captureSource: CaptureSource {
    CaptureSource(rawValue: captureSourceRaw) ?? .iPhoneCamera
  }

  init(wearables: WearablesInterface?, wearablesVM: WearablesViewModel?) {
    self.wearablesViewModel = wearablesVM
    self._viewModel = StateObject(wrappedValue: StreamSessionViewModel(wearables: wearables))
  }

  var body: some View {
    Group {
      if captureSource == .glasses,
        let wearablesViewModel,
        wearablesViewModel.registrationState != .registered,
        !glassesRegistered,
        !wearablesViewModel.hasMockDevice
      {
        HomeScreenView(viewModel: wearablesViewModel) {
          glassesRegistered = true
        }
      } else {
        GlassifAIExperienceView(
          captureSource: captureSource,
          glassesImage: viewModel.currentVideoFrame,
          glassesStatus: viewModel.hasActiveDevice
            ? (viewModel.streamingStatus == .streaming ? "Connected" : "Available")
            : (wearablesViewModel == nil ? "Unavailable on this device" : "Not connected"),
          glassesVideoIsLive: viewModel.streamingStatus == .streaming
            && viewModel.currentVideoFrame != nil,
          glassesNeedSystemSettings: viewModel.glassesIssue == .localNetworkPermissionNeeded,
          voice: voice,
          camera: camera,
          cameraControls: cameraControls)
      }
    }
    .task {
      Self.bindCameraControls(cameraControls, camera: camera, viewModel: viewModel, voice: voice)
      cameraControls.setBackground(scenePhase == .background, callConnected: voice.callConnected)
      cameraControls.select(captureSource)
      voice.selectAudioSource(captureSource)
      voice.refreshAudioRoute()
      glassesRegistered =
        wearablesViewModel?.registrationState == .registered
        || wearablesViewModel?.hasMockDevice == true
    }
    .onChange(of: captureSourceRaw) { _, _ in
      gestures.reset()
      cameraControls.select(captureSource)
      voice.selectAudioSource(captureSource)
    }
    .onChange(of: cameraControls.wantsCamera) { _, enabled in
      if !enabled { gestures.reset() }
    }
    .onChange(of: voice.isActive) { _, isActive in
      gestures.reset()
      if isActive, captureSource == .glasses, let state = viewModel.cameraStreamState {
        _ = gestures.receive(state)
      }
    }
    .onChange(of: viewModel.cameraStreamState) { _, state in
      guard captureSource == .glasses, cameraControls.wantsCamera, voice.isActive, let state else {
        return
      }
      // DAT reports a generic stream stop for both user gestures and hardware
      // failures. Only the pause/resume signal is safe to use during a call.
      if gestures.receive(state) == .toggleMicrophoneMute {
        voice.toggleMicrophoneMuted()
      }
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active: voice.recordVisionScene(.active)
      case .inactive: voice.recordVisionScene(.inactive)
      case .background: voice.recordVisionScene(.background)
      @unknown default: break
      }
      if phase == .active || phase == .background {
        cameraControls.setBackground(phase == .background, callConnected: voice.callConnected)
      }
      guard phase == .active else { return }
      if cameraControls.wantsCamera, captureSource == .iPhoneCamera,
        AVCaptureDevice.authorizationStatus(for: .video) != .authorized
      {
        cameraControls.captureFailed(
          .iPhoneCamera, id: nil, message: "Allow Camera access in iPhone Settings.")
      }
      voice.refreshAudioRoute()
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: AVCaptureSession.runtimeErrorNotification,
        object: camera.captureSession
      )
      .compactMap { [camera] _ in camera.captureGeneration }
      .receive(on: RunLoop.main)
    ) { id in
      cameraControls.captureFailed(
        .iPhoneCamera, id: id, message: "The iPhone camera stopped. Turn it on to try again.")
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: AVCaptureSession.wasInterruptedNotification,
        object: camera.captureSession
      )
      .compactMap { [camera] _ in camera.captureGeneration }
      .receive(on: RunLoop.main)
    ) { id in
      if camera.captureSession.isInterrupted {
        cameraControls.captureFailed(
          .iPhoneCamera, id: id,
          message: "The iPhone camera was interrupted. Turn it on to try again.")
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: AVCaptureSession.didStopRunningNotification,
        object: camera.captureSession
      )
      .compactMap { [camera] _ in camera.captureGeneration }
      .receive(on: RunLoop.main)
    ) { id in
      if cameraControls.state == .on, !camera.captureSession.isRunning {
        cameraControls.captureFailed(
          .iPhoneCamera, id: id, message: "The iPhone camera stopped. Turn it on to try again.")
      }
    }
    .onDisappear {
      cameraControls.request(false)
      Task { await voice.stop() }
    }
  }

  @MainActor
  static func bindCameraControls(
    _ controls: CameraControls, camera: GlassifAICamera,
    viewModel: StreamSessionViewModel, voice: GlassifAIRealtimeSession
  ) {
    controls.start = { [weak controls, weak camera, weak viewModel] source, id in
      guard let controls else { return "Camera controls are unavailable." }
      let isCurrent = { [weak controls] in controls?.allowsCapture(source, id: id) == true }
      switch source {
      case .iPhoneCamera:
        guard let camera else { return "The iPhone camera is unavailable." }
        return await camera.start(id: id, isCurrent: isCurrent)
      case .glasses:
        guard let viewModel else { return "The glasses camera is unavailable." }
        return await viewModel.startCapture(id: id, isCurrent: isCurrent)
      }
    }
    controls.stop = { [camera, viewModel] source in
      switch source {
      case .iPhoneCamera: return await camera.stop()
      case .glasses: return await viewModel.stopCapture()
      }
    }
    voice.onCallEnded = { [weak controls] in controls?.request(false) }
    controls.invalidateVision = { [weak camera, weak voice, weak controls, weak viewModel] in
      if controls?.source == .glasses, controls?.wantsCamera == false {
        VisionDiagnostics.record(.stopRequested, in: .glasses, session: VisionDiagnostics.currentSession)
      }
      let background = controls?.inBackground == true
      viewModel?.invalidateFrames(inBackground: background)
      camera?.invalidateFrames()
      voice?.clearVision(inBackground: background)
    }
    let submitFrame: (Data, UUID, UUID?, Date) -> Void = {
      [weak controls, weak voice] jpeg, id, diagnostics, receivedAt in
      guard controls?.acceptsFrame(id) == true else {
        VisionDiagnostics.record(.frameInvalidated, in: .cache, session: diagnostics)
        return
      }
      voice?.submitVisionJPEG(jpeg, diagnostics: diagnostics, at: receivedAt)
    }
    camera.onVisionJPEG = { submitFrame($0, $1, $2, Date()) }
    viewModel.onVisionJPEG = submitFrame
    viewModel.onCaptureFailure = { [weak controls] id, message in
      controls?.captureFailed(.glasses, id: id, message: message)
    }
    viewModel.onStreamPaused = { [weak controls] in controls?.setPaused($0, id: $1) }
    voice.onCameraCommand = { [weak controls] command in
      guard let controls else {
        return .failure(.init(message: "Camera controls are unavailable."))
      }
      return await controls.setEnabled(command.enabled)
    }
  }
}
