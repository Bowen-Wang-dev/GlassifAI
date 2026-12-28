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
  let onCall: () -> Void
  let onMicrophone: () -> Void
  let onInterrupt: () -> Void

  var body: some View {
    NativeActionGroup {
      VStack(spacing: 12) {
        Button(action: onCall) {
          Label(
            presentation.primaryAction,
            systemImage: presentation.isActive ? "phone.down.fill" : "waveform"
          )
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle(prominent: true)
        .tint(presentation.isActive ? .red : GlassifAITheme.accent)
        .disabled(presentation.isConnecting)
        .accessibilityHint(
          presentation.isActive
            ? "Ends ChatGPT voice" : "Starts a live ChatGPT voice conversation")

        if presentation.isActive && !presentation.isConnecting {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { secondaryActions }
            VStack(spacing: 12) { secondaryActions }
          }
        }
      }
    }
    .controlSize(.large)
  }

  @ViewBuilder private var secondaryActions: some View {
    Button(action: onMicrophone) {
      Label(
        presentation.isMicrophoneMuted ? "Unmute" : "Mute",
        systemImage: presentation.isMicrophoneMuted ? "mic.fill" : "mic.slash.fill"
      )
      .frame(maxWidth: .infinity, minHeight: 44)
    }
    .nativeActionStyle()
    .accessibilityLabel(presentation.isMicrophoneMuted ? "Unmute microphone" : "Mute microphone")

    if presentation.phase == .speaking {
      Button(action: onInterrupt) {
        Label("Interrupt", systemImage: "hand.raised")
          .frame(maxWidth: .infinity, minHeight: 44)
      }
      .nativeActionStyle()
      .accessibilityHint("Stops the current response and keeps listening")
    }
  }
}

#if DEBUG
  private struct ConversationComponentPreview: View {
    let phase: ConversationPresentation.Phase
    var muted = false
    var permission = ConversationPresentation.MicrophonePermission.allowed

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
            presentation: presentation, onCall: {}, onMicrophone: {}, onInterrupt: {}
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
