import SwiftUI

struct ConversationSummary: View {
  let presentation: ConversationPresentation
  @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 44

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Group {
        if presentation.isConnecting {
          ProgressView().controlSize(.large)
        } else {
          Image(systemName: presentation.symbol)
            .font(.system(size: symbolSize, weight: .medium))
            .foregroundStyle(.tint)
        }
      }
      .frame(minHeight: 52, alignment: .leading)
      .accessibilityHidden(true)
      Text(presentation.title)
        .font(.largeTitle.bold())
        .accessibilityAddTraits(.isHeader)
      Text(presentation.detail)
        .font(.body)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct ConversationCaption: View {
  let role: String
  let text: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(role).font(.headline).accessibilityAddTraits(.isHeader)
      Text(text)
        .font(.body)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

struct ConversationActions: View {
  let presentation: ConversationPresentation
  let camera: CameraControls
  let cameraStatus: String
  var phoneOutput: Binding<PhoneAudioOutput>? = nil
  var actualAudioOutput = ""
  let onCall: (_ shouldStart: Bool) async -> Void
  let onMicrophone: () -> Void
  let onInterrupt: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var pendingCallChange: CallChange?

  private struct CallChange {
    let id = UUID()
    let shouldStart: Bool
  }

  private var showsInCallActions: Bool {
    pendingCallChange?.shouldStart ?? presentation.isActive
  }

  private var callAnimation: Animation {
    .easeInOut(duration: reduceMotion ? 0.22 : 0.32)
  }

  private let controlDiameter: CGFloat = 48

  var body: some View {
    VStack(spacing: 18) {
      ZStack {
        labeledControl("Camera") { cameraAction }
          .opacity(showsInCallActions ? 0 : 1)
          .allowsHitTesting(!showsInCallActions)
          .accessibilityHidden(showsInCallActions)

        inCallActions
          .opacity(showsInCallActions ? 1 : 0)
          .allowsHitTesting(showsInCallActions)
          .accessibilityHidden(!showsInCallActions)
      }
      .controlSize(.small)
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

      ZStack {
        primaryAction(shouldStart: true)
          .opacity(showsInCallActions ? 0 : 1)
          .allowsHitTesting(!showsInCallActions)
          .accessibilityHidden(showsInCallActions)

        primaryAction(shouldStart: false)
          .opacity(showsInCallActions ? 1 : 0)
          .allowsHitTesting(showsInCallActions)
          .accessibilityHidden(!showsInCallActions)
      }
    }
    .frame(maxWidth: 360)
    .padding(.horizontal, 20)
    .frame(maxWidth: .infinity)
    .animation(callAnimation, value: showsInCallActions)
    .disabled(pendingCallChange != nil)
    .onChange(of: presentation.isActive) { _, active in
      if pendingCallChange?.shouldStart == active { pendingCallChange = nil }
    }
    .onDisappear { pendingCallChange = nil }
  }

  private func changeCall(shouldStart: Bool) {
    guard pendingCallChange == nil else { return }
    let change = CallChange(shouldStart: shouldStart)
    if shouldStart {
      // Native setup runs off the main actor, so it can overlap the animation.
      withAnimation(callAnimation) { pendingCallChange = change }
      performCallChange(change)
    } else {
      // Native teardown can still block rendering. Finish the exit animation first.
      withAnimation(callAnimation) {
        pendingCallChange = change
      } completion: {
        performCallChange(change)
      }
    }
  }

  private func performCallChange(_ change: CallChange) {
    Task { @MainActor in
      guard pendingCallChange?.id == change.id else { return }
      await onCall(change.shouldStart)
      if pendingCallChange?.id == change.id { pendingCallChange = nil }
    }
  }

  private var inCallActions: some View {
    HStack(spacing: 8) {
      labeledControl("Camera") { cameraAction }
      if let phoneOutput {
        labeledControl("Audio") { audioAction(phoneOutput) }
      }
      labeledControl(presentation.isMicrophoneMuted ? "Unmute" : "Mute") { microphoneAction }
      labeledControl("Interrupt") { interruptAction }
    }
  }

  private func labeledControl<Control: View>(
    _ title: LocalizedStringKey, @ViewBuilder control: () -> Control
  ) -> some View {
    VStack(spacing: 5) {
      control()
        .font(.title3.weight(.semibold))
      Text(title)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity)
  }

  private func primaryAction(shouldStart: Bool) -> some View {
    let title = shouldStart ? readyCallTitle : endCallTitle
    let shortTitle = shouldStart ? accessibleSizeCallTitle : accessibleSizeEndTitle
    let symbol = shouldStart ? "waveform" : "phone.down.fill"

    return Button {
      changeCall(shouldStart: shouldStart)
    } label: {
      Group {
        if typeSize.isAccessibilitySize {
          Text(shortTitle)
        } else {
          Label(title, systemImage: symbol)
        }
      }
      .font(.headline)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 54)
    }
    .nativeActionStyle(prominent: true)
    .buttonBorderShape(.capsule)
    .tint(shouldStart ? GlassifAITheme.accent : .red)
    .accessibilityLabel(title)
  }

  private var readyCallTitle: String {
    if case .failed = presentation.phase { return presentation.primaryAction }
    return "Start conversation"
  }

  private var accessibleSizeCallTitle: LocalizedStringKey {
    if case .failed = presentation.phase { return "Retry call" }
    return "Start call"
  }

  private var endCallTitle: String {
    presentation.isConnecting ? "Cancel connection" : "End conversation"
  }

  private var accessibleSizeEndTitle: LocalizedStringKey {
    presentation.isConnecting ? "Cancel call" : "End call"
  }

  private func audioAction(_ selection: Binding<PhoneAudioOutput>) -> some View {
    Menu {
      Picker("Audio output", selection: selection) {
        Label("Speaker", systemImage: "speaker.wave.2").tag(PhoneAudioOutput.speaker)
        Label("Receiver", systemImage: "ear").tag(PhoneAudioOutput.receiver)
      }
    } label: {
      Image(systemName: selection.wrappedValue == .speaker ? "speaker.wave.2.fill" : "ear")
        .frame(width: controlDiameter, height: controlDiameter)
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .disabled(presentation.isConnecting)
    .accessibilityLabel("Audio output")
    .accessibilityValue(actualAudioOutput)
  }

  private var cameraAction: some View {
    let title =
      camera.needsStopRetry
      ? "Retry stopping camera"
      : camera.wantsCamera ? "Turn camera off" : "Turn camera on"
    return Button {
      camera.request(!camera.wantsCamera && !camera.needsStopRetry)
    } label: {
      Group {
        if camera.state == .starting || camera.state == .stopping {
          ProgressView().controlSize(.regular)
        } else {
          Image(systemName: camera.state == .on ? "video.fill" : "video.slash")
        }
      }
      .frame(width: controlDiameter, height: controlDiameter)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .accessibilityLabel(title)
    .accessibilityValue(cameraStatus)
  }

  private var microphoneAction: some View {
    Button(action: onMicrophone) {
      Label(
        presentation.isMicrophoneMuted ? "Unmute microphone" : "Mute microphone",
        systemImage: presentation.isMicrophoneMuted ? "mic.slash" : "mic.fill"
      )
      .labelStyle(.iconOnly)
      .frame(width: controlDiameter, height: controlDiameter)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .disabled(presentation.isConnecting)
    .accessibilityValue(presentation.isMicrophoneMuted ? "Muted" : "On")
  }

  private var interruptAction: some View {
    Button(action: onInterrupt) {
      Label("Interrupt", systemImage: "hand.raised")
        .labelStyle(.iconOnly)
      .frame(width: controlDiameter, height: controlDiameter)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .disabled(presentation.phase != .speaking)
    .accessibilityHint("Stops the current response and keeps listening")
  }
}

#if DEBUG
  private struct ConversationComponentPreview: View {
    let phase: ConversationPresentation.Phase
    var muted = false
    var permission = ConversationPresentation.MicrophonePermission.allowed
    @State private var camera = CameraControls()
    @State private var phoneOutput = PhoneAudioOutput.speaker

    private var presentation: ConversationPresentation {
      .init(phase: phase, isMicrophoneMuted: muted, microphonePermission: permission)
    }

    var body: some View {
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            ConversationSummary(presentation: presentation)
            SessionStatusRow(
              title: "Microphone", value: presentation.microphoneStatus, symbol: "mic")
            if phase == .speaking {
              ConversationCaption(
                role: "Iris",
                text: "Here is what I can see. You can ask a follow-up question at any time.")
            }
          }.padding(20)
        }
        .navigationTitle("Iris")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
          ConversationActions(
            presentation: presentation, camera: camera, cameraStatus: "Camera off",
            phoneOutput: $phoneOutput, actualAudioOutput: "Speaker",
            onCall: { _ in }, onMicrophone: {}, onInterrupt: {}
          )
          .padding(.vertical, 12).background(Color(uiColor: .systemBackground))
        }
      }
    }
  }

  #Preview("Ready · Light · Compact", traits: .fixedLayout(width: 320, height: 568)) {
    ConversationComponentPreview(phase: .ready).preferredColorScheme(.light)
  }
  #Preview("Speaking · Dark", traits: .fixedLayout(width: 393, height: 852)) {
    ConversationComponentPreview(phase: .speaking).preferredColorScheme(.dark)
  }
  #Preview("Muted · Accessibility", traits: .fixedLayout(width: 393, height: 852)) {
    ConversationComponentPreview(phase: .listening, muted: true).dynamicTypeSize(.accessibility3)
  }
  #Preview("Connecting", traits: .fixedLayout(width: 393, height: 852)) {
    ConversationComponentPreview(phase: .connecting)
  }
  #Preview("Error · Wide", traits: .fixedLayout(width: 744, height: 600)) {
    ConversationComponentPreview(
      phase: .failed("The connection was lost. Check your internet connection and try again."))
  }
  #Preview("Permission denied", traits: .fixedLayout(width: 393, height: 852)) {
    ConversationComponentPreview(phase: .ready, permission: .denied)
  }
#endif
