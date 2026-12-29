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

  var body: some View {
    ZStack(alignment: .bottom) {
      NativeActionGroup {
        readyActions.padding(.horizontal, 20)
      }
      .opacity(showsInCallActions ? 0 : 1)
      .offset(y: !reduceMotion && showsInCallActions ? 8 : 0)
      .allowsHitTesting(!showsInCallActions)
      .accessibilityHidden(showsInCallActions)

      NativeActionGroup {
        inCallActions
      }
      .opacity(showsInCallActions ? 1 : 0)
      .offset(y: !reduceMotion && !showsInCallActions ? 8 : 0)
      .allowsHitTesting(showsInCallActions)
      .accessibilityHidden(!showsInCallActions)
    }
    .animation(callAnimation, value: showsInCallActions)
    .disabled(pendingCallChange != nil)
    .onChange(of: presentation.isActive) { _, active in
      if pendingCallChange?.shouldStart == active { pendingCallChange = nil }
    }
    .onDisappear { pendingCallChange = nil }
    .frame(height: presentation.isActive && showsInCallActions ? 68 : nil, alignment: .bottom)
    .controlSize(.large)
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
    GeometryReader { geometry in
      let count: CGFloat = phoneOutput == nil ? 4 : 5
      let slotWidth = geometry.size.width / count
      // The native style adds to the label size. Keep the whole circle inside its slot.
      let diameter = min(56, max(32, slotWidth - 16))
      callControls(diameter: diameter, slotWidth: slotWidth)
        .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .frame(height: 68)
    .padding(.horizontal, 12)
    .controlSize(.small)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  @ViewBuilder private var readyActions: some View {
    if typeSize.isAccessibilitySize {
      VStack(spacing: 12) {
        callAction
        cameraAction(diameter: 44)
      }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          cameraAction(diameter: 44)
          callAction
        }
        VStack(spacing: 12) {
          callAction
          cameraAction(diameter: 44)
        }
      }
    }
  }

  private var callAction: some View {
    Button {
      changeCall(shouldStart: true)
    } label: {
      Group {
        if typeSize.isAccessibilitySize {
          Text(accessibleSizeCallTitle)
        } else {
          Label(
            readyCallTitle,
            systemImage: "waveform")
        }
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 44)
    }
    .nativeActionStyle(prominent: true)
    .tint(GlassifAITheme.accent)
    .accessibilityLabel(readyCallTitle)
    .accessibilityHint("Starts a live ChatGPT voice conversation")
  }

  private var readyCallTitle: String {
    if case .failed = presentation.phase { return presentation.primaryAction }
    return "Start conversation"
  }

  private var accessibleSizeCallTitle: LocalizedStringKey {
    if case .failed = presentation.phase { return "Retry call" }
    return "Start call"
  }

  private func callControls(diameter: CGFloat, slotWidth: CGFloat) -> some View {
    HStack(spacing: 0) {
      if let phoneOutput {
        audioAction(phoneOutput, diameter: diameter).frame(width: slotWidth)
      }
      cameraAction(diameter: diameter).frame(width: slotWidth)
      microphoneAction(diameter: diameter).frame(width: slotWidth)
      interruptAction(diameter: diameter).frame(width: slotWidth)
      endAction(diameter: diameter).frame(width: slotWidth)
    }
    .font(.title3.weight(.semibold))
  }

  private func endAction(diameter: CGFloat) -> some View {
    Button {
      changeCall(shouldStart: false)
    } label: {
      Image(systemName: "phone.down.fill")
        .frame(width: diameter, height: diameter)
    }
    .nativeActionStyle(prominent: true)
    .tint(.red)
    .buttonBorderShape(.circle)
    .accessibilityLabel(presentation.isConnecting ? "Cancel connection" : "End conversation")
  }

  private func audioAction(_ selection: Binding<PhoneAudioOutput>, diameter: CGFloat) -> some View {
    Menu {
      Picker("Audio output", selection: selection) {
        Label("Speaker", systemImage: "speaker.wave.2").tag(PhoneAudioOutput.speaker)
        Label("Receiver", systemImage: "ear").tag(PhoneAudioOutput.receiver)
      }
    } label: {
      Image(systemName: selection.wrappedValue == .speaker ? "speaker.wave.2.fill" : "ear")
        .frame(width: diameter, height: diameter)
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .disabled(presentation.isConnecting)
    .accessibilityLabel("Audio output")
    .accessibilityValue(actualAudioOutput)
  }

  private func cameraAction(diameter: CGFloat) -> some View {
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
      .frame(width: diameter, height: diameter)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .accessibilityLabel(title)
    .accessibilityValue(cameraStatus)
  }

  private func microphoneAction(diameter: CGFloat) -> some View {
    Button(action: onMicrophone) {
      Label(
        presentation.isMicrophoneMuted ? "Unmute microphone" : "Mute microphone",
        systemImage: presentation.isMicrophoneMuted ? "mic.slash" : "mic.fill"
      )
      .labelStyle(.iconOnly)
      .frame(width: diameter, height: diameter)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .disabled(presentation.isConnecting)
    .accessibilityValue(presentation.isMicrophoneMuted ? "Muted" : "On")
  }

  private func interruptAction(diameter: CGFloat) -> some View {
    Button(action: onInterrupt) {
      Label("Interrupt", systemImage: "hand.raised")
        .labelStyle(.iconOnly)
        .frame(width: diameter, height: diameter)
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
