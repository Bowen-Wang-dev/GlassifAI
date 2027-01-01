import AVFoundation
import MWDATCore
import MWDATMockDevice
import UIKit
import XCTest

@testable import GlassifAI

#if DEBUG
@MainActor
final class ForegroundVisionTests: XCTestCase {
  func testGlassesFrameTravelsFromCameraThroughVisionToVoiceHandoff() async throws {
    do {
      try Wearables.configure()
    } catch WearablesError.alreadyConfigured {}

    MockDeviceKit.shared.enable()
    addTeardownBlock { await MockDeviceKit.shared.disable() }
    let glasses = try MockDeviceKit.shared.pairGlasses(model: .metaGlasses)
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plant", withExtension: "mp4"))
    glasses.services.camera.setCameraFeed(fileURL: clip)
    glasses.powerOn()
    glasses.unfold()
    glasses.don()
    try await Task.sleep(for: .seconds(1))

    let voice = GlassifAIRealtimeSession()
    let phoneCamera = GlassifAICamera()
    let stream = StreamSessionViewModel(wearables: Wearables.shared)
    let controls = CameraControls()
    StreamSessionView.bindCameraControls(controls, camera: phoneCamera, viewModel: stream, voice: voice)
    defer { stream.stopSession() }
    let submitJPEG = try XCTUnwrap(stream.onVisionJPEG)
    var submittedFrame: (Data, UUID, UUID?, Date)?
    stream.onVisionJPEG = { jpeg, id, diagnostics, date in
      submittedFrame = (jpeg, id, diagnostics, date)
      submitJPEG(jpeg, id, diagnostics, date)
    }

    let question = "我手里拿的是什么？"
    let answer = "你手里拿着一株植物。"
    var requests: [URLRequest] = []
    var replies: [(id: String, text: String)] = []
    voice.beginVisionReplay(.init(
      credentials: {
        (.init(accessToken: "test-token", refreshToken: nil, idToken: nil,
          accountId: "test-account", expiresAt: nil), ["test-vision-model"])
      },
      performRequest: { request in
        requests.append(request)
        let event = try JSONSerialization.data(withJSONObject: [
          "type": "response.output_text.delta", "delta": answer,
        ])
        let body = "data: " + String(decoding: event, as: UTF8.self) + "\n\ndata: [DONE]\n\n"
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil))
        return (Data(body.utf8), response)
      },
      completeDelegation: { id, text in
        replies.append((id, text))
        return true
      }))
    voice.replayCallEvent(try turn(role: "user", transcript: "你好"))
    voice.replayCallEvent(try turn(role: "assistant", transcript: "你好，我在。"))
    XCTAssertEqual(voice.userTranscript, "你好")
    XCTAssertEqual(voice.assistantCaption, "你好，我在。")
    XCTAssertTrue(requests.isEmpty)

    controls.select(.glasses)
    let cameraStarted = await controls.setEnabled(true)
    XCTAssertEqual(try cameraStarted.get(), true)
    let deadline = ContinuousClock.now + .seconds(10)
    while !stream.hasReceivedFirstFrame, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertTrue(stream.hasReceivedFirstFrame)

    voice.replayCallEvent(try turn(role: "user", transcript: question))
    await voice.replaySidebandEvent(delegation(id: "vision-1", question: question), handoffID: "vision-1")
    XCTAssertEqual(requests.count, 1)
    let request = try XCTUnwrap(requests.first)
    XCTAssertEqual(request.httpMethod, "POST")
    XCTAssertEqual(request.url?.path, "/backend-api/codex/responses")
    XCTAssertEqual(request.value(forHTTPHeaderField: "chatgpt-account-id"), "test-account")
    let body = try XCTUnwrap(request.httpBody)
    let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let turns = try XCTUnwrap(payload["input"] as? [[String: Any]])
    let content = try XCTUnwrap(turns.first?["content"] as? [[String: String]])
    XCTAssertEqual(content.first?["text"], question)
    let imageURL = try XCTUnwrap(content.first { $0["type"] == "input_image" }?["image_url"])
    let jpegPrefix = "data:image/jpeg;base64,"
    XCTAssertTrue(imageURL.hasPrefix(jpegPrefix))
    let jpeg = try XCTUnwrap(Data(base64Encoded: String(imageURL.dropFirst(jpegPrefix.count))))
    let submitted = try XCTUnwrap(submittedFrame)
    XCTAssertEqual(jpeg, submitted.0)
    XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
    let image = try XCTUnwrap(UIImage(data: jpeg))
    XCTAssertEqual(image.size, try XCTUnwrap(stream.currentVideoFrame).size)
    XCTAssertEqual(replies.count, 1)
    XCTAssertEqual(replies.first?.id, "vision-1")
    XCTAssertEqual(replies.first?.text, answer)

    let cameraStopped = await controls.setEnabled(false)
    XCTAssertEqual(try cameraStopped.get(), false)
    submitJPEG(submitted.0, submitted.1, submitted.2, submitted.3)
    await voice.replaySidebandEvent(delegation(id: "vision-2", question: question), handoffID: "vision-2")
    XCTAssertEqual(requests.count, 1)
    XCTAssertEqual(replies.count, 2)
    XCTAssertEqual(replies.last?.id, "vision-2")
    XCTAssertTrue(replies.last?.text.hasPrefix("No fresh camera frame") == true)
  }

  // AVAssetReader supplies actual compressed HEVC samples. Only the lifecycle,
  // camera driver and HTTP/voice endpoints are simulated.
  func testHEVCBackgroundFrameReachesDelegationAndUnlockResumesPreview() async throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plant", withExtension: "mp4"))
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(tracks.first), outputSettings: nil)
    reader.add(output)
    XCTAssertTrue(reader.startReading())
    defer { reader.cancelReading() }
    func sample() throws -> CMSampleBuffer {
      while let sample = output.copyNextSampleBuffer() {
        guard let format = sample.formatDescription else { continue }
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kCMVideoCodecType_HEVC)
        XCTAssertNil(sample.imageBuffer)
        return sample
      }
      throw NSError(domain: "Missing HEVC sample", code: 1)
    }

    let voice = GlassifAIRealtimeSession()
    let controls = CameraControls()
    let stream = StreamSessionViewModel(wearables: nil)
    StreamSessionView.bindCameraControls(controls, camera: GlassifAICamera(), viewModel: stream, voice: voice)
    var stopped = 0
    var captureID: UUID?
    controls.start = { _, id in captureID = id; return nil }
    controls.stop = { _ in stopped += 1; return nil }
    var images: [Data] = []
    var answers: [String] = []
    voice.beginVisionReplay(.init(
      credentials: {
        (.init(accessToken: "test", refreshToken: nil, idToken: nil,
          accountId: "test", expiresAt: nil), ["vision-test"])
      },
      performRequest: { request in
        let body = try XCTUnwrap(request.httpBody)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let turns = try XCTUnwrap(payload["input"] as? [[String: Any]])
        let content = try XCTUnwrap(turns.first?["content"] as? [[String: String]])
        let url = try XCTUnwrap(content.first { $0["type"] == "input_image" }?["image_url"])
        images.append(try XCTUnwrap(Data(base64Encoded: String(url.dropFirst("data:image/jpeg;base64,".count)))))
        let response = try XCTUnwrap(HTTPURLResponse(
          url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"plant\"}\n\n".utf8), response)
      },
      completeDelegation: { _, result in answers.append(result); return true }))
    controls.select(.glasses)
    _ = await controls.setEnabled(true)
    let id = try XCTUnwrap(captureID)
    func ask(_ name: String) async {
      await voice.replaySidebandEvent(delegation(id: name, question: "What is here?"), handoffID: name)
    }
    func feed(background: Bool) async throws -> Data {
      let finished = expectation(description: "New HEVC frame")
      var delivered: Data?
      stream.frames.submit(try sample()) { preview, jpeg, date, diagnostics in
        XCTAssertEqual(preview == nil, background)
        if let jpeg {
          delivered = jpeg
          stream.onVisionJPEG?(jpeg, id, diagnostics, date)
        }
        finished.fulfill()
      }
      await fulfillment(of: [finished], timeout: 3)
      return try XCTUnwrap(delivered)
    }

    let a = try await feed(background: false)
    // Hold the main actor through the transition so the old delivery is still queued.
    let late = try sample()
    stream.frames.submit(late) { _, _, _, _ in XCTFail("Pre-lock delivery crossed into background") }
    controls.setBackground(true, callConnected: voice.callConnected)
    stream.frames.submit(late) { _, _, _, _ in XCTFail("Duplicate PTS refreshed the cache") }
    XCTAssertEqual(controls.state, .on)
    await ask("before-first-background-frame")
    XCTAssertTrue(images.isEmpty)
    XCTAssertTrue(answers.last?.hasPrefix("No fresh camera frame") == true)
    let b = try await feed(background: true)
    XCTAssertNotEqual(a, b)
    await ask("background")
    XCTAssertEqual(images, [b])
    XCTAssertEqual(answers.last, "plant")
    controls.setBackground(false)
    await ask("before-first-foreground-frame")
    XCTAssertEqual(images.count, 1)
    let c = try await feed(background: false)
    await ask("unlocked")
    XCTAssertEqual(images, [b, c])
    controls.setBackground(true, callConnected: voice.callConnected)
    let lastBackgroundJPEG = try await feed(background: true)
    await voice.stop()
    stream.onVisionJPEG?(lastBackgroundJPEG, id, nil, Date())
    await ask("after-call-ended")
    XCTAssertEqual(images, [b, c])
    XCTAssertFalse(controls.acceptsFrame(id))
    XCTAssertFalse(controls.wantsCamera)
    _ = await controls.setEnabled(false)
    XCTAssertEqual(stopped, 1)
    XCTAssertEqual(controls.state, .off)
    XCTAssertFalse(voice.callConnected)
  }

  func testGlassesRequireConnectedCallAndCannotStartInBackground() async throws {
    let controls = CameraControls()
    controls.select(.glasses)
    var starts = 0
    var stops = 0
    controls.start = { _, _ in starts += 1; return nil }
    controls.stop = { _ in stops += 1; return nil }
    _ = await controls.setEnabled(true)
    controls.setBackground(true, callConnected: false)
    _ = await controls.setEnabled(false)
    XCTAssertEqual(stops, 1)
    _ = await controls.setEnabled(true)
    XCTAssertFalse(controls.wantsCamera)
    controls.setBackground(false)
    XCTAssertEqual(starts, 1)
    _ = await controls.setEnabled(true)
    controls.setBackground(true, callConnected: true)
    _ = await controls.setEnabled(false)
    _ = await controls.setEnabled(true)
    XCTAssertFalse(controls.wantsCamera)
    XCTAssertEqual(stops, 2)
    XCTAssertEqual(starts, 2)
  }

  func testBackgroundAgeStartsAtReceiptAndForegroundKeepsItsLimit() {
    let now = Date()
    var cache = VisionFrameCache()
    cache.inBackground = true
    cache.submit(Data([1]), at: now)
    XCTAssertNotNil(cache.freshJPEG(at: now.addingTimeInterval(2)))
    XCTAssertNil(cache.freshJPEG(at: now.addingTimeInterval(3.1)))
    cache.clear()
    cache.inBackground = false
    cache.submit(Data([2]), at: now)
    XCTAssertEqual(cache.freshJPEG(at: now.addingTimeInterval(9)), Data([2]))
  }

  private func turn(role: String, transcript: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
      "type": "turn.done", "turn": ["role": role, "transcript": transcript],
    ])
  }

  private func delegation(id: String, question: String) -> [String: Any] {
    [
      "type": "delegation.created",
      "item": ["type": "delegation", "target": "client", "id": id,
        "content": [["type": "input_text", "text": question]]],
    ]
  }
}
#endif
