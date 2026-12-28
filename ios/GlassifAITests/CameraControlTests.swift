import Foundation
import XCTest

#if canImport(GlassifAI)
  @testable import GlassifAI
#endif

final class CameraControlTests: XCTestCase {
  @MainActor
  func testInitialSelectionAndForegroundDoNotStartCapture() async {
    let controls = CameraControls()
    controls.start = { _, _ in
      XCTFail("Capture needs an explicit request")
      return nil
    }
    controls.select(.glasses)
    controls.setBackground(true)
    controls.setBackground(false)
    controls.select(.iPhoneCamera)
    XCTAssertEqual(controls.state, .off)
    XCTAssertFalse(controls.wantsCamera)
  }

  @MainActor
  func testVoiceAndUIShareStateAndInvalidateFramesOnStop() async {
    let controls = CameraControls()
    var id: UUID?
    var cache = VisionFrameCache()
    controls.start = { _, generation in
      id = generation
      return nil
    }
    controls.stop = { _ in nil }
    controls.invalidateVision = { cache.clear() }
    controls.request(true)
    let started = await controls.setEnabled(true)
    XCTAssertEqual(try started.get(), true)
    XCTAssertEqual(controls.state, .on)
    guard let id else { return XCTFail("The camera should have started") }
    XCTAssertTrue(controls.acceptsFrame(id))
    cache.submit(Data([1]))

    controls.request(false)
    XCTAssertNil(cache.freshJPEG())
    XCTAssertFalse(controls.acceptsFrame(id))
    let stopped = await controls.setEnabled(false)
    XCTAssertEqual(try stopped.get(), false)
    XCTAssertEqual(controls.state, .off)
    _ = await controls.setEnabled(true)
    XCTAssertFalse(controls.acceptsFrame(id))
  }

  @MainActor
  func testRapidChangesStopOldSourceBeforeStartingNewSource() async {
    let controls = CameraControls()
    var events: [String] = []
    var awaitingStart: CheckedContinuation<Void, Never>?
    controls.start = { source, _ in
      events.append("start \(source.rawValue)")
      if source == .iPhoneCamera { await withCheckedContinuation { awaitingStart = $0 } }
      return nil
    }
    controls.stop = { source in
      events.append("stop \(source.rawValue)")
      return nil
    }
    controls.request(true)
    while awaitingStart == nil { await Task.yield() }
    controls.request(false)
    controls.select(.glasses)
    XCTAssertFalse(controls.wantsCamera)
    controls.request(true)
    controls.request(true)
    awaitingStart?.resume()
    let result = await controls.setEnabled(true)
    XCTAssertEqual(try result.get(), true)
    XCTAssertEqual(events, ["start iphone", "stop iphone", "start glasses"])
  }

  @MainActor
  func testFailureDisconnectAndReconnectionRequireNewRequest() async {
    let controls = CameraControls()
    controls.select(.glasses)
    var starts = 0
    var stops = 0
    var id: UUID?
    controls.start = { _, generation in
      starts += 1
      id = generation
      return starts == 1 ? "Permission denied" : nil
    }
    controls.stop = { _ in
      stops += 1
      return nil
    }
    _ = await controls.setEnabled(true)
    XCTAssertEqual(controls.state, .failed("Permission denied"))
    _ = await controls.setEnabled(true)
    XCTAssertEqual(controls.state, .on)
    controls.captureFailed(.glasses, id: UUID(), message: "stale")
    XCTAssertEqual(controls.state, .on)
    controls.captureFailed(.glasses, id: id, message: "Disconnected")
    // Wait for the driver's stop without replacing the genuine failure.
    while controls.state == .stopping { await Task.yield() }
    XCTAssertEqual(controls.state, .failed("Disconnected"))
    controls.setBackground(true)
    controls.setBackground(false)
    XCTAssertEqual(starts, 2)
    XCTAssertEqual(stops, 2)
    XCTAssertFalse(controls.wantsCamera)
  }

  @MainActor
  func testFailedStopBlocksSourceSwitchUntilOldCameraStops() async {
    let controls = CameraControls()
    var sources: [CaptureSource] = []
    var canStop = false
    controls.start = { source, _ in
      sources.append(source)
      return nil
    }
    controls.stop = { _ in canStop ? nil : "Stop timed out" }
    _ = await controls.setEnabled(true)
    controls.select(.glasses)
    _ = await controls.setEnabled(true)
    XCTAssertEqual(controls.state, .failed("Stop timed out"))
    XCTAssertEqual(sources, [.iPhoneCamera])
    canStop = true
    _ = await controls.setEnabled(true)
    XCTAssertEqual(sources, [.iPhoneCamera, .glasses])
    XCTAssertEqual(controls.state, .on)
  }

  @MainActor
  func testBackgroundDisablesPhoneAndDoesNotRestartOnReturn() async {
    let controls = CameraControls()
    var starts = 0
    controls.start = { _, _ in
      starts += 1
      return nil
    }
    controls.stop = { _ in nil }
    _ = await controls.setEnabled(true)
    controls.setBackground(true)
    _ = await controls.setEnabled(false)
    _ = await controls.setEnabled(true)
    XCTAssertFalse(controls.wantsCamera)
    controls.setBackground(false)
    XCTAssertEqual(starts, 1)
  }

  @MainActor
  func testPausedGlassesInvalidateFramesAndCannotConfirmEnabled() async throws {
    let controls = CameraControls()
    controls.select(.glasses)
    var generation: UUID?
    controls.start = { _, id in
      generation = id
      return nil
    }
    _ = await controls.setEnabled(true)
    let id = try XCTUnwrap(generation)
    controls.setPaused(true, id: id)
    XCTAssertFalse(controls.acceptsFrame(id))
    let result = await controls.setEnabled(true)
    XCTAssertThrowsError(try result.get())
    controls.setPaused(false, id: id)
    XCTAssertTrue(controls.acceptsFrame(id))
  }

  func testCameraCommandsRequireUnambiguousCompletedUserTurn() {
    let now = ContinuousClock.now
    var gate = CameraVoiceAuthorization()
    for command in ["Turn on the camera.", "Enable vision!", "打开摄像头。", "开启视觉。"] {
      XCTAssertEqual(CameraVoiceCommand(transcript: command), .enable)
      gate.recordUserTurn(command, now: now)
      XCTAssertTrue(gate.consume(.enable, now: now))
      XCTAssertFalse(gate.consume(.enable, now: now))
    }
    for command in ["Turn off the camera.", "Disable vision!", "关闭摄像头。", "关闭视觉。"] {
      XCTAssertEqual(CameraVoiceCommand(transcript: command), .disable)
    }
    for utterance in [
      "Don't turn on the camera", "How do I turn on the camera?", "他说打开摄像头", "不要关闭视觉",
    ] {
      gate.recordUserTurn(utterance, now: now)
      XCTAssertNil(CameraVoiceCommand(transcript: utterance))
      XCTAssertFalse(gate.consume(.enable, now: now))
      XCTAssertFalse(gate.consume(.disable, now: now))
    }
    gate.recordUserTurn("Disable vision", now: now)
    XCTAssertFalse(gate.consume(.enable, now: now))
    XCTAssertFalse(gate.consume(.disable, now: now + .seconds(6)))
  }

  func testVisionCacheFreshnessAndGeneration() {
    let date = Date()
    var cache = VisionFrameCache()
    let oldGeneration = cache.generation
    cache.submit(Data([2]), at: date)
    XCTAssertEqual(cache.freshJPEG(at: date), Data([2]))
    XCTAssertNil(cache.freshJPEG(at: date.addingTimeInterval(11)))
    cache.clear()
    XCTAssertNotEqual(cache.generation, oldGeneration)
    XCTAssertNil(cache.freshJPEG(at: date))
  }

  func testPhoneAudioDefaultAndGlassesPolicy() {
    var policy = ConversationAudioPolicy()
    XCTAssertTrue(policy.defaultsToSpeaker(hasExternalRoute: false))
    XCTAssertFalse(policy.defaultsToSpeaker(hasExternalRoute: true))
    policy.phoneOutput = .receiver
    XCTAssertFalse(policy.defaultsToSpeaker(hasExternalRoute: false))
    policy.source = .glasses
    XCTAssertTrue(policy.prefersBluetoothHFP)
    XCTAssertFalse(policy.defaultsToSpeaker(hasExternalRoute: false))
    policy.source = .iPhoneCamera
    XCTAssertFalse(policy.prefersBluetoothHFP)
    XCTAssertFalse(policy.defaultsToSpeaker(hasExternalRoute: false))
    policy.phoneOutput = .speaker
    XCTAssertTrue(policy.defaultsToSpeaker(hasExternalRoute: false))
  }
}
