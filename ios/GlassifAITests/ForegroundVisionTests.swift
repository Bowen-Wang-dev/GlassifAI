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
    XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
    let image = try XCTUnwrap(UIImage(data: jpeg))
    XCTAssertEqual(image.size, try XCTUnwrap(stream.currentVideoFrame).size)
    XCTAssertEqual(replies.count, 1)
    XCTAssertEqual(replies.first?.id, "vision-1")
    XCTAssertEqual(replies.first?.text, answer)

    let cameraStopped = await controls.setEnabled(false)
    XCTAssertEqual(try cameraStopped.get(), false)
    await voice.replaySidebandEvent(delegation(id: "vision-2", question: question), handoffID: "vision-2")
    XCTAssertEqual(requests.count, 1)
    XCTAssertEqual(replies.count, 2)
    XCTAssertEqual(replies.last?.id, "vision-2")
    XCTAssertTrue(replies.last?.text.hasPrefix("No fresh camera frame") == true)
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
