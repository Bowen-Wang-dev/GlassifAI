import Foundation
import XCTest

@testable import GlassifAI

#if DEBUG
final class VisionDiagnosticsTests: XCTestCase {
  func testExportsAggregateCountsAndRelativeTimes() async throws {
    let session = UUID()
    let destination = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: destination) }

    VisionDiagnostics.begin(session)
    VisionDiagnostics.record(.active, in: .lifecycle, session: session)
    VisionDiagnostics.record(.requestedHEVC, in: .glasses, session: session,
      sample: .init(requestedFPS: 2))
    VisionDiagnostics.record(
      .received, in: .glasses, session: session,
      sample: .init(width: 720, height: 1280, ptsSeconds: 1_000, bytes: 900))
    try await Task.sleep(for: .milliseconds(10))
    VisionDiagnostics.record(
      .received, in: .glasses, session: session,
      sample: .init(width: 504, height: 896, ptsSeconds: 1_000.25, bytes: 300))
    VisionDiagnostics.record(.background, in: .lifecycle, session: session)
    VisionDiagnostics.record(.decodeSubmitted, in: .glassesBackground, session: session, count: 2)
    VisionDiagnostics.record(.decodeFailed, in: .glassesBackground, session: session)
    VisionDiagnostics.record(
      .jpegEncoded, in: .glassesBackground, session: session, sample: .init(bytes: 400, jpegQuality: 0.92))
    VisionDiagnostics.record(
      .jpegEncoded, in: .glassesBackground, session: session, sample: .init(bytes: 600, jpegQuality: 0.85))
    VisionDiagnostics.record(.cached, in: .cache, session: session, count: 2)
    VisionDiagnostics.record(.requested, in: .request, session: session, count: 2)
    VisionDiagnostics.record(.noFreshFrame, in: .request, session: session)
    VisionDiagnostics.record(.httpStarted, in: .request, session: session,
      sample: .init(bytes: 900, durationMilliseconds: 100, jpegBytes: 600))
    VisionDiagnostics.record(
      .completed, in: .request, session: session, sample: .init(durationMilliseconds: 150))

    let write = try XCTUnwrap(VisionDiagnostics.finish(session, to: destination))
    await waitForExport(write)
    let data = try Data(contentsOf: destination)
    let report = try JSONDecoder().decode(Report.self, from: data)
    let received = try XCTUnwrap(report.stages["glasses.received"])
    XCTAssertEqual(report.schemaVersion, 1)
    XCTAssertEqual(received.count, 2)
    XCTAssertEqual(report.stages["glasses.requestedHEVC"]?.lastRequestedFPS, 2)
    XCTAssertEqual(received.totalBytes, 1_200)
    XCTAssertEqual(received.lastBytes, 300)
    XCTAssertEqual(received.maxBytes, 900)
    let fps = try XCTUnwrap(received.observedFPS)
    XCTAssertGreaterThan(fps, 0)
    XCTAssertEqual(try XCTUnwrap(received.meanBytesPerSecond) / fps, 300, accuracy: 0.001)
    XCTAssertEqual(received.lastWidth, 504)
    XCTAssertEqual(received.lastHeight, 896)
    XCTAssertEqual(received.resolutionCounts, ["720x1280": 1, "504x896": 1])
    XCTAssertEqual(received.lastPTSOffsetMilliseconds, 250)
    XCTAssertEqual(report.stages["glassesBackground.decodeSubmitted"]?.count, 2)
    XCTAssertEqual(report.stages["glassesBackground.decodeFailed"]?.count, 1)
    let encoded = report.stages["glassesBackground.jpegEncoded"]
    XCTAssertEqual(encoded?.totalBytes, 1_000)
    XCTAssertEqual(encoded?.lastJPEGQuality, 0.85)
    XCTAssertEqual(encoded?.jpegQualityCounts, ["0.92": 1, "0.85": 1])
    XCTAssertEqual(report.stages["cache.cached"]?.count, 2)
    XCTAssertEqual(report.stages["request.requested"]?.count, 2)
    XCTAssertEqual(report.stages["request.noFreshFrame"]?.count, 1)
    XCTAssertEqual(report.stages["request.httpStarted"]?.totalBytes, 900)
    XCTAssertEqual(report.stages["request.completed"]?.maxDurationMilliseconds, 150)
    XCTAssertEqual(report.sceneTransitions.map(\.state), ["active", "background"])
    XCTAssertEqual(report.sceneTransitions.first?.stages["glasses.received"]?.count, 2)
    let background = try XCTUnwrap(report.sceneTransitions.last)
    XCTAssertNil(background.stages["glasses.received"])
    XCTAssertEqual(background.stages["cache.cached"]?.count, 2)
    XCTAssertEqual(background.requests.map(\.event), [
      "request.requested", "request.noFreshFrame", "request.httpStarted", "request.completed",
    ])
    XCTAssertEqual(background.requests[2].cachedAtMilliseconds, background.stages["cache.cached"]?.lastMilliseconds)
    XCTAssertEqual(background.requests[2].frameAgeMilliseconds, 100)
    XCTAssertEqual(background.requests[2].jpegBytes, 600)
    let times = report.sceneTransitions.map(\.milliseconds)
    XCTAssertEqual(times, times.sorted())
    XCTAssertLessThanOrEqual(try XCTUnwrap(times.last), report.elapsedMilliseconds)
    let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(Set(root.keys), [
      "schemaVersion", "elapsedMilliseconds", "stages", "sceneTransitions", "omittedSceneTransitions",
    ])
  }

  func testIgnoresEventsAndFinishCallsFromPreviousSessions() async throws {
    let previous = UUID()
    let current = UUID()
    let destination = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: destination) }

    VisionDiagnostics.begin(previous)
    VisionDiagnostics.record(.received, in: .phone, session: previous)
    VisionDiagnostics.begin(current)
    VisionDiagnostics.record(.received, in: .phone, session: previous)
    VisionDiagnostics.record(.jpegFailed, in: .phone, session: nil)
    VisionDiagnostics.record(.received, in: .glasses, session: current)
    XCTAssertNil(VisionDiagnostics.finish(previous, to: destination))
    XCTAssertEqual(VisionDiagnostics.currentSession, current)
    let write = try XCTUnwrap(VisionDiagnostics.finish(current, to: destination))
    XCTAssertNil(VisionDiagnostics.currentSession)
    VisionDiagnostics.record(.received, in: .phone, session: current)
    await waitForExport(write)

    let data = try Data(contentsOf: destination)
    let report = try JSONDecoder().decode(Report.self, from: data)
    XCTAssertEqual(Set(report.stages.keys), ["glasses.received"])
    XCTAssertEqual(report.stages["glasses.received"]?.count, 1)
  }

  private func waitForExport(_ write: DispatchWorkItem) async {
    await withCheckedContinuation { continuation in
      write.notify(queue: .global()) { continuation.resume() }
    }
  }

  private struct Report: Decodable {
    let schemaVersion: Int
    let elapsedMilliseconds: Int
    let stages: [String: Stage]
    let sceneTransitions: [SceneTransition]
  }

  private struct Stage: Decodable {
    let count: Int
    let lastMilliseconds: Int?
    let lastRequestedFPS: Int?
    let lastBytes: Int?
    let maxBytes: Int?
    let lastJPEGQuality: Double?
    let resolutionCounts: [String: Int]?
    let jpegQualityCounts: [String: Int]?
    let observedFPS: Double?
    let meanBytesPerSecond: Double?
    let lastWidth: Int?
    let lastHeight: Int?
    let lastPTSOffsetMilliseconds: Double?
    let totalBytes: Int?
    let maxDurationMilliseconds: Int?
  }

  private struct SceneTransition: Decodable {
    struct Request: Decodable {
      let event: String
      let cachedAtMilliseconds: Int?
      let frameAgeMilliseconds: Int?
      let jpegBytes: Int?
    }
    let stages: [String: Stage]
    let requests: [Request]
    let state: String
    let milliseconds: Int
  }
}
#endif
