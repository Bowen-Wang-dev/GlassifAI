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
  let onCall: () -> Void
  let onMicrophone: () -> Void
  let onInterrupt: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NativeActionGroup {
      if presentation.isActive {
        VStack(spacing: 12) {
          callAction
          HStack(spacing: 12) {
            cameraAction
            if !presentation.isConnecting {
              microphoneAction
              if presentation.phase == .speaking { interruptAction }
            }
          }
        }
      } else if typeSize.isAccessibilitySize {
        VStack(spacing: 12) {
          callAction
          cameraAction
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            cameraAction
            callAction
          }
          VStack(spacing: 12) {
            callAction
            cameraAction
          }
        }
      }
    }
    .controlSize(.large)
  }

  private var callAction: some View {
    Button(action: onCall) {
      Group {
        if typeSize.isAccessibilitySize {
          Text(accessibleSizeCallTitle)
        } else {
          Label(
            presentation.primaryAction,
            systemImage: presentation.isActive ? "phone.down.fill" : "waveform")
        }
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 44)
    }
    .nativeActionStyle(prominent: true)
    .tint(presentation.isActive ? .red : GlassifAITheme.accent)
    .disabled(presentation.isConnecting)
    .accessibilityLabel(presentation.primaryAction)
    .accessibilityHint(
      presentation.isActive
        ? "Ends ChatGPT voice" : "Starts a live ChatGPT voice conversation")
  }

  private var accessibleSizeCallTitle: LocalizedStringKey {
    switch presentation.phase {
    case .ready: "Start call"
    case .failed: "Retry call"
    case .connecting: "Connecting"
    case .listening, .thinking, .speaking: "End call"
    }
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
            .font(.body.weight(.semibold))
        }
      }
      .frame(minWidth: 44, minHeight: 44)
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
      .font(.body.weight(.semibold))
      .frame(minWidth: 44, minHeight: 44)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .accessibilityValue(presentation.isMicrophoneMuted ? "Muted" : "On")
  }

  private var interruptAction: some View {
    Button(action: onInterrupt) {
      Label("Interrupt", systemImage: "hand.raised")
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .frame(minWidth: 44, minHeight: 44)
    }
    .nativeActionStyle()
    .buttonBorderShape(.circle)
    .accessibilityHint("Stops the current response and keeps listening")
  }
}

#if DEBUG
  private struct ConversationComponentPreview: View {
    let phase: ConversationPresentation.Phase
    var muted = false
    var permission = ConversationPresentation.MicrophonePermission.allowed
    @State private var camera = CameraControls()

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
                role: "GlassifAI",
                text: "Here is what I can see. You can ask a follow-up question at any time.")
            }
          }.padding(20)
        }
        .navigationTitle("GlassifAI")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
          ConversationActions(
            presentation: presentation, camera: camera, cameraStatus: "Camera off",
            onCall: {}, onMicrophone: {}, onInterrupt: {}
          )
          .padding().background(Color(uiColor: .systemBackground))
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
