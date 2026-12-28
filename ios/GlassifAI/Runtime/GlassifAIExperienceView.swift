import AVFoundation
import Combine
import SwiftUI
import UIKit

struct GlassifAIExperienceView: View {
  let captureSource: CaptureSource
  let glassesImage: UIImage?
  let glassesPlaceholder: (title: String, caption: String)
  let glassesSDKAvailable: Bool
  let glassesStatus: String
  let glassesVideoIsLive: Bool
  let glassesNeedSystemSettings: Bool
  @ObservedObject var voice: GlassifAIRealtimeSession
  @ObservedObject var camera: GlassifAICamera
  @State private var auth = ChatGPTAuthSession.shared
  @State private var showSettings = false
  @State private var showVideo = false
  @State private var microphonePermission = ConversationPresentation.MicrophonePermission
    .undetermined
  @State private var audioRoute = AudioRoutePresentation(inputs: [], outputs: [])
  @State private var cameraAccessDenied = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  private var presentation: ConversationPresentation {
    let phase: ConversationPresentation.Phase
    switch voice.state {
    case .disconnected: phase = .ready
    case .connecting: phase = .connecting
    case .listening: phase = .listening
    case .thinking: phase = .thinking
    case .speaking: phase = .speaking
    case .failed(let message): phase = .failed(message)
    }
    return .init(
      phase: phase, isMicrophoneMuted: voice.isMicrophoneMuted,
      microphonePermission: microphonePermission)
  }

  private var videoIsLive: Bool {
    captureSource == .iPhoneCamera ? camera.isRunning : glassesVideoIsLive
  }

  private var videoStatus: String {
    if captureSource == .glasses {
      if !glassesSDKAvailable { return "Glasses unavailable" }
      return videoIsLive ? "Live from glasses" : glassesPlaceholder.title
    }
    if cameraAccessDenied { return "Camera access needed" }
    if camera.errorMessage != nil { return "Camera unavailable" }
    return camera.isRunning ? "Live from iPhone" : "Camera starting"
  }

  private var videoDetail: String {
    if captureSource == .glasses {
      if !glassesSDKAvailable {
        return
          "Glasses support is unavailable on this device. Choose the iPhone camera in Settings."
      }
      return videoIsLive
        ? "Your glasses camera is available for visual questions." : glassesPlaceholder.caption
    }
    return camera.errorMessage
      ?? "The iPhone back camera supplies visual context for your questions."
  }

  private var needsSystemSettings: Bool {
    captureSource == .iPhoneCamera ? cameraAccessDenied : glassesNeedSystemSettings
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          ConversationSummary(presentation: presentation)
          if microphonePermission == .denied {
            VStack(alignment: .leading, spacing: 8) {
              Label("Microphone access needed", systemImage: "mic.slash")
                .font(.headline)
              Text(
                "Allow Microphone access for GlassifAI in iPhone Settings, then try the conversation again."
              )
              .foregroundStyle(.secondary)
              OpenSystemSettingsButton()
            }
          }
          if !voice.assistantCaption.isEmpty {
            ConversationCaption(role: "GlassifAI", text: voice.assistantCaption)
          } else if !voice.userTranscript.isEmpty {
            ConversationCaption(role: "You", text: voice.userTranscript)
          }
          sessionStatus
          videoPreviewButton
          if !videoIsLive {
            VStack(alignment: .leading, spacing: 8) {
              Text(videoDetail).font(.subheadline).foregroundStyle(.secondary)
              if needsSystemSettings { OpenSystemSettingsButton() }
              Button("Review connection settings") { showSettings = true }
                .frame(minHeight: 44)
            }
          }
        }
        .frame(maxWidth: 640)
        .padding(20)
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("GlassifAI")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Settings", systemImage: "gearshape") { showSettings = true }
            .frame(minWidth: 44, minHeight: 44)
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        ConversationActions(
          presentation: presentation,
          onCall: {
            Task {
              if voice.isActive {
                await voice.stop()
              } else {
                await voice.start(prefersBluetoothHFP: captureSource == .glasses)
              }
            }
          },
          onMicrophone: { voice.toggleMicrophoneMuted() },
          onInterrupt: { voice.stopSpeaking() }
        )
        .frame(maxWidth: 640)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground))
      }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .sheet(isPresented: $showVideo) {
      VideoPreviewView(
        source: captureSource, cameraPreview: camera.previewSurface,
        glassesImage: glassesImage, isLive: videoIsLive, status: videoStatus,
        detail: videoDetail, needsSystemSettings: needsSystemSettings)
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: voice.state)
    .sensoryFeedback(trigger: voice.state) { _, state in
      switch state {
      case .listening: .success
      case .failed: .error
      default: nil
      }
    }
    .onAppear {
      UIApplication.shared.isIdleTimerDisabled = true
      refreshDeviceStatus()
    }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    .onChange(of: voice.state) { _, _ in refreshDeviceStatus() }
    .onChange(of: camera.errorMessage) { _, _ in refreshDeviceStatus() }
    .onChange(of: camera.isRunning) { _, _ in refreshDeviceStatus() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { refreshDeviceStatus() }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        .receive(on: RunLoop.main)
    ) { _ in
      refreshDeviceStatus()
    }
  }

  private var sessionStatus: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Session").font(.headline).accessibilityAddTraits(.isHeader)
      SessionStatusRow(
        title: "ChatGPT", value: auth.isAuthenticated ? "Account connected" : "Not connected",
        symbol: "bubble.left.and.bubble.right")
      SessionStatusRow(title: "Glasses", value: glassesStatus, symbol: "eyeglasses")
      SessionStatusRow(
        title: "Microphone", value: presentation.microphoneStatus,
        symbol: voice.isMicrophoneMuted ? "mic.slash" : "mic")
      SessionStatusRow(title: "Audio input", value: audioRoute.input, symbol: "waveform")
      SessionStatusRow(title: "Audio output", value: audioRoute.output, symbol: "speaker.wave.2")
      SessionStatusRow(title: "Video", value: videoStatus, symbol: "video")
    }
  }

  private var videoPreviewButton: some View {
    Button {
      showVideo = true
    } label: {
      HStack(spacing: 16) {
        VideoFrameView(
          source: captureSource, cameraPreview: camera.previewSurface,
          glassesImage: glassesImage, isLive: videoIsLive
        )
        .frame(width: 88, height: 66)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        VStack(alignment: .leading, spacing: 4) {
          Text("Video preview").font(.headline)
          Text(captureSource.label).font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(.secondary)
      }
      .padding(.vertical, 4)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Open video preview. \(videoStatus)")
    .accessibilityHint("Expands the current camera view")
  }

  /// Read-only presentation. Routing and permission requests remain with their
  /// existing owners in the realtime and camera implementations.
  private func refreshDeviceStatus() {
    switch AVAudioApplication.shared.recordPermission {
    case .granted: microphonePermission = .allowed
    case .denied: microphonePermission = .denied
    case .undetermined: microphonePermission = .undetermined
    @unknown default: microphonePermission = .undetermined
    }
    let route = AVAudioSession.sharedInstance().currentRoute
    audioRoute = .init(inputs: route.inputs.map(\.portName), outputs: route.outputs.map(\.portName))
    let cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
    cameraAccessDenied = cameraPermission == .denied || cameraPermission == .restricted
  }
}
