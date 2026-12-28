import XCTest

#if canImport(GlassifAI)
  @testable import GlassifAI
#endif

final class ConversationPresentationTests: XCTestCase {
  private func display(
    _ phase: ConversationPresentation.Phase,
    muted: Bool = false,
    permission: ConversationPresentation.MicrophonePermission = .allowed
  ) -> ConversationPresentation {
    .init(phase: phase, isMicrophoneMuted: muted, microphonePermission: permission)
  }

  func testReadyDoesNotClaimAnActiveMicrophone() {
    let value = display(.ready)
    XCTAssertFalse(value.isActive)
    XCTAssertEqual(value.microphoneStatus, "Not in a conversation")
    XCTAssertEqual(value.primaryAction, "Start conversation")
  }

  func testConnectingIsActiveButDoesNotClaimListening() {
    let value = display(.connecting)
    XCTAssertTrue(value.isActive)
    XCTAssertTrue(value.isConnecting)
    XCTAssertEqual(value.microphoneStatus, "Connecting")
    XCTAssertEqual(value.primaryAction, "Connecting…")
  }

  func testListeningDistinguishesMutedMicrophone() {
    XCTAssertEqual(display(.listening).title, "Listening")
    XCTAssertEqual(display(.listening).microphoneStatus, "On")
    XCTAssertEqual(display(.listening, muted: true).title, "Microphone muted")
    XCTAssertEqual(display(.listening, muted: true).microphoneStatus, "Muted")
  }

  func testMutedMicrophoneDoesNotHideAssistantSpeaking() {
    let value = display(.speaking, muted: true)
    XCTAssertEqual(value.title, "Speaking")
    XCTAssertEqual(value.microphoneStatus, "Muted")
    XCTAssertEqual(value.primaryAction, "End conversation")
  }

  func testThinkingIsActiveAndMayBeEnded() {
    let value = display(.thinking)
    XCTAssertTrue(value.isActive)
    XCTAssertEqual(value.title, "Thinking")
    XCTAssertEqual(value.primaryAction, "End conversation")
  }

  func testFailureRetainsRecoveryDetailEvenIfPreviouslyMuted() {
    let value = display(.failed("Connection lost. Try again."), muted: true)
    XCTAssertFalse(value.isActive)
    XCTAssertEqual(value.title, "Conversation interrupted")
    XCTAssertEqual(value.detail, "Connection lost. Try again.")
    XCTAssertEqual(value.primaryAction, "Try conversation again")
    XCTAssertEqual(value.microphoneStatus, "Not in a conversation")
  }

  func testPermissionDenialTakesPrecedenceOverActiveState() {
    for phase: ConversationPresentation.Phase in [
      .ready, .connecting, .listening, .thinking, .speaking,
    ] {
      XCTAssertEqual(display(phase, permission: .denied).microphoneStatus, "Access denied")
    }
  }

  func testUndeterminedPermissionDoesNotClaimAccess() {
    XCTAssertEqual(
      display(.listening, permission: .undetermined).microphoneStatus, "Permission not yet granted")
    XCTAssertEqual(
      display(.ready, permission: .undetermined).microphoneStatus, "Permission not yet granted")
  }

  func testDisconnectedStateIgnoresPreviousMuteForHeadline() {
    XCTAssertEqual(display(.ready, muted: true).title, "Ready to talk")
    XCTAssertEqual(display(.ready, muted: true).microphoneStatus, "Not in a conversation")
  }

  func testMissingAudioRouteDoesNotInventBluetoothConnection() {
    let route = AudioRoutePresentation(inputs: [], outputs: [])
    XCTAssertEqual(route.input, "No active input")
    XCTAssertEqual(route.output, "No active output")
  }

  func testAudioInputAndOutputRemainIndependent() {
    let route = AudioRoutePresentation(inputs: ["Built-in microphone"], outputs: ["iPhone speaker"])
    XCTAssertEqual(route.input, "Built-in microphone")
    XCTAssertEqual(route.output, "iPhone speaker")
    let changed = AudioRoutePresentation(inputs: ["Bluetooth HFP"], outputs: ["Headphones"])
    XCTAssertEqual(changed.input, "Bluetooth HFP")
    XCTAssertEqual(changed.output, "Headphones")
    XCTAssertNotEqual(route, changed)
  }

  func testMultipleAudioPortsRemainVisible() {
    let route = AudioRoutePresentation(
      inputs: ["Input A", "Input B"], outputs: ["Output A", "Output B"])
    XCTAssertEqual(route.input, "Input A, Input B")
    XCTAssertEqual(route.output, "Output A, Output B")
  }

  func testPersistedCameraSourceValuesStayCompatible() {
    XCTAssertEqual(CaptureSource.defaultsKey, "captureSource")
    XCTAssertEqual(CaptureSource(rawValue: "iphone"), .iPhoneCamera)
    XCTAssertEqual(CaptureSource(rawValue: "glasses"), .glasses)
    XCTAssertNil(CaptureSource(rawValue: "unknown"))
  }
}
