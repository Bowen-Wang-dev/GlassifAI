import Foundation

/// Display-only interpretation. It never starts capture, requests permission,
/// changes an audio route, or owns an authenticated session.
struct ConversationPresentation: Equatable {
  enum Phase: Equatable {
    case ready, connecting, listening, thinking, speaking
    case failed(String)
  }

  enum MicrophonePermission: Equatable {
    case undetermined, allowed, denied
  }

  let phase: Phase
  let isMicrophoneMuted: Bool
  let microphonePermission: MicrophonePermission

  var isActive: Bool {
    switch phase {
    case .connecting, .listening, .thinking, .speaking: true
    case .ready, .failed: false
    }
  }

  var isConnecting: Bool { phase == .connecting }

  var title: String {
    switch phase {
    case .ready: "Ready to talk"
    case .connecting: "Connecting to ChatGPT"
    case .failed: "Conversation interrupted"
    case .listening: isMicrophoneMuted ? "Microphone muted" : "Listening"
    case .thinking: "Thinking"
    case .speaking: "Speaking"
    }
  }

  var detail: String {
    switch phase {
    case .ready: "Start a conversation, then ask a question aloud."
    case .connecting: "Setting up your live voice session."
    case .listening:
      isMicrophoneMuted
        ? "Unmute when you’re ready to speak."
        : "Ask anything, including a question about what you see."
    case .thinking: "ChatGPT is preparing a response."
    case .speaking: "You can interrupt the response at any time."
    case .failed(let message): message
    }
  }

  var symbol: String {
    switch phase {
    case .ready: "waveform"
    case .connecting: "bubble.left.and.bubble.right"
    case .listening: isMicrophoneMuted ? "mic.slash" : "ear"
    case .thinking: "ellipsis.bubble"
    case .speaking: "waveform"
    case .failed: "exclamationmark.bubble"
    }
  }

  var primaryAction: String {
    if isConnecting { return "Connecting…" }
    if isActive { return "End conversation" }
    if case .failed = phase { return "Try conversation again" }
    return "Start conversation"
  }

  var microphoneStatus: String {
    if microphonePermission == .denied { return "Access denied" }
    if microphonePermission == .undetermined { return "Permission not yet granted" }
    guard isActive else { return "Not in a conversation" }
    if isConnecting { return "Connecting" }
    return isMicrophoneMuted ? "Muted" : "On"
  }
}

struct AudioRoutePresentation: Equatable {
  let inputs: [String]
  let outputs: [String]

  var input: String { inputs.isEmpty ? "No active input" : inputs.joined(separator: ", ") }
  var output: String { outputs.isEmpty ? "No active output" : outputs.joined(separator: ", ") }
}
