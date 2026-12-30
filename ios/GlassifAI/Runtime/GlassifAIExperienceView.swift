import AVFoundation
import Combine
import SwiftUI
import UIKit

struct GlassifAIExperienceView: View {
  let captureSource: CaptureSource
  let glassesImage: UIImage?
  let glassesStatus: String
  let glassesVideoIsLive: Bool
  let glassesNeedSystemSettings: Bool
  @ObservedObject var voice: GlassifAIRealtimeSession
  @ObservedObject var camera: GlassifAICamera
  @State private var auth = ChatGPTAuthSession.shared
  @State private var showSettings = false
  @State private var videoRowCenterY: CGFloat?
  @State private var videoPreviewOriginY: CGFloat?
  @State private var microphonePermission = ConversationPresentation.MicrophonePermission
    .undetermined
  let cameraControls: CameraControls
  @State private var cameraAccessDenied = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let previewCoordinateSpace = "experience"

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
    guard cameraControls.state == .on, cameraControls.source == captureSource else { return false }
    return captureSource == .iPhoneCamera ? camera.isRunning : glassesVideoIsLive
  }

  private var videoStatus: String {
    switch cameraControls.state {
    case .off: "Camera off"
    case .starting: "Starting camera…"
    case .stopping: "Stopping camera…"
    case .paused: "Camera paused"
    case .on:
      if !videoIsLive {
        "Waiting for video"
      } else {
        captureSource == .glasses ? "Live from glasses" : "Live from iPhone"
      }
    case .failed: "Camera unavailable"
    }
  }

  private var videoDetail: String? {
    if case .failed(let message) = cameraControls.state { return message }
    return nil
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
                "Allow Microphone access for Iris in iPhone Settings, then try the conversation again."
              )
              .foregroundStyle(.secondary)
              OpenSystemSettingsButton()
            }
          }
          if !voice.assistantCaption.isEmpty {
            ConversationCaption(role: "Iris", text: voice.assistantCaption)
          } else if !voice.userTranscript.isEmpty {
            ConversationCaption(role: "You", text: voice.userTranscript)
          }
          sessionStatus
          videoPreviewButton
          if let videoDetail {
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
      .navigationTitle("Iris")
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
          camera: cameraControls,
          cameraStatus: videoStatus,
          phoneOutput: captureSource == .iPhoneCamera ? phoneOutput : nil,
          actualAudioOutput: voice.audioRoute.output,
          onCall: { shouldStart in
            guard voice.isActive != shouldStart else { return }
            if shouldStart {
              await voice.start()
            } else {
              await voice.stop()
            }
          },
          onMicrophone: { voice.toggleMicrophoneMuted() },
          onInterrupt: { voice.stopSpeaking() }
        )
        .frame(maxWidth: 640)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground))
      }
    }
    .accessibilityHidden(videoPreviewOriginY != nil)
    .overlay { videoPreviewOverlay }
    .coordinateSpace(name: Self.previewCoordinateSpace)
    .sheet(isPresented: $showSettings) { SettingsView() }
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
    .onChange(of: cameraControls.state) { _, _ in refreshDeviceStatus() }
    .onChange(of: camera.isRunning) { _, _ in refreshDeviceStatus() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { refreshDeviceStatus() }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        .receive(on: RunLoop.main)
    ) { _ in
      if !voice.isActive { voice.refreshAudioRoute() }
    }
  }

  private var sessionStatus: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Session").font(.headline).accessibilityAddTraits(.isHeader)
      SessionStatusRow(
        title: "ChatGPT", value: auth.isAuthenticated ? "Account connected" : "Not connected"
      ) {
        ChatGPTGlyph()
      }
      SessionStatusRow(title: "Glasses", value: glassesStatus) {
        Image(.irisGlasses)
      }
      SessionStatusRow(
        title: "Microphone", value: presentation.microphoneStatus,
        symbol: voice.isMicrophoneMuted ? "mic.slash" : "mic")
      if voice.isActive || captureSource == .glasses {
        SessionStatusRow(title: "Audio input", value: voice.audioRoute.input, symbol: "waveform")
        SessionStatusRow(
          title: "Audio output", value: voice.audioRoute.output, symbol: "speaker.wave.2")
      }
      if let message = voice.audioRouteMessage {
        Text(message).font(.subheadline).foregroundStyle(.secondary)
      }
      SessionStatusRow(title: "Video", value: videoStatus, symbol: "video")

    }
  }

  private var phoneOutput: Binding<PhoneAudioOutput> {
    Binding(get: { voice.phoneOutput }, set: { voice.selectPhoneOutput($0) })
  }

  private var videoPreviewButton: some View {
    Button {
      withAnimation(.easeInOut(duration: 0.3)) {
        videoPreviewOriginY = videoRowCenterY
      }
    } label: {
      HStack(spacing: 16) {
        VideoFrameView(
          source: captureSource, camera: camera,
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
    .onGeometryChange(for: CGFloat.self) { geometry in
      geometry.frame(in: .named(Self.previewCoordinateSpace)).midY
    } action: { centerY in
      videoRowCenterY = centerY
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Open video preview. \(videoStatus)")
    .accessibilityHint("Expands the current camera view")
  }

  private var videoPreviewOverlay: some View {
    GeometryReader { geometry in
      ZStack {
        if videoPreviewOriginY != nil {
          Color.black.opacity(0.35)
            .ignoresSafeArea()
            .onTapGesture(perform: closeVideoPreview)
            .accessibilityHidden(true)
            .transition(.opacity)
            .zIndex(1)
        }

        if let originY = videoPreviewOriginY {
          let margin: CGFloat = 16
          let width = min(520, max(1, geometry.size.width - 2 * margin))
          let height = min(620, max(1, geometry.size.height - 2 * margin))
          let minCenterY = margin + height / 2
          let maxCenterY = geometry.size.height - minCenterY
          let centerY = min(max(originY, minCenterY), maxCenterY)
          // Keep the scale pivot on the row even when the panel must move to fit.
          let anchorY = min(1, max(0, 0.5 + (originY - centerY) / height))

          VideoPreviewView(
            source: captureSource, camera: camera,
            glassesImage: glassesImage, isLive: videoIsLive, status: videoStatus,
            detail: videoDetail, needsSystemSettings: needsSystemSettings,
            onClose: closeVideoPreview
          )
          .frame(width: width, height: height)
          .transition(
            reduceMotion ? .opacity : .scale(scale: 0.08, anchor: .init(x: 0.5, y: anchorY))
              .combined(with: .opacity)
          )
          .offset(y: centerY - geometry.size.height / 2)
          .zIndex(2)
        }
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }

  private func closeVideoPreview() {
    withAnimation(.easeInOut(duration: 0.3)) {
      videoPreviewOriginY = nil
    }
  }

  /// The realtime session owns route policy and publishes the actual ports.
  private func refreshDeviceStatus() {
    switch AVAudioApplication.shared.recordPermission {
    case .granted: microphonePermission = .allowed
    case .denied: microphonePermission = .denied
    case .undetermined: microphonePermission = .undetermined
    @unknown default: microphonePermission = .undetermined
    }
    let cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
    cameraAccessDenied = cameraPermission == .denied || cameraPermission == .restricted
  }
}
