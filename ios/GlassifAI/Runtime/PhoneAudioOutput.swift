enum PhoneAudioOutput: Hashable {
  case speaker, receiver
}

struct ConversationAudioPolicy: Equatable, Sendable {
  var source: CaptureSource = .iPhoneCamera
  var phoneOutput: PhoneAudioOutput = .speaker

  var prefersBluetoothHFP: Bool { source == .glasses }

  // Let the system select accessories. Only change the built-in fallback.
  func defaultsToSpeaker(hasExternalRoute: Bool) -> Bool {
    source == .iPhoneCamera && phoneOutput == .speaker && !hasExternalRoute
  }
}
