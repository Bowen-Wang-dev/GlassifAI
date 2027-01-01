import CoreMedia
import CoreVideo
import Foundation
import os

/// Records aggregate measurements for one Iris conversation in Debug builds.
enum VisionDiagnostics {
  enum Source: String {
    case glasses, glassesForeground, glassesBackground, phone, cache, request, realtime, lifecycle
  }

  enum Event: String {
    case active, inactive, background
    case received, droppedBeforeProcessing, missingBuffer
    case requestedHEVC, streaming, streamPaused, streamStopped, staleFrame, waitingForSync
    case streamError, sessionPaused, sessionStopped, stopRequested
    case decodeSubmitted, decoded, decodeFailed
    case rendered, renderFailed
    case jpegThrottled, jpegEncoded, jpegFailed, jpegOversize
    case cached, cacheInvalidated
    case requested, noFreshFrame, frameInvalidated, authFailed, noModel, preparationFailed
    case callConnected, sidebandReady, sidebandClosed, sidebandUserTurn
    case delegationReplyQueued, delegationReplyFailed
    case httpResponse, httpStarted, httpFailed, invalidResponse, completed, cancelled
  }

  struct Sample {
    var width: Int? = nil
    var height: Int? = nil
    var ptsSeconds: Double? = nil
    var bytes: Int? = nil
    var durationMilliseconds: Int? = nil
    var statusCode: Int? = nil
    var requestedFPS: Int? = nil
    var jpegQuality: Double? = nil
    var jpegBytes: Int? = nil

    init(
      width: Int? = nil, height: Int? = nil, ptsSeconds: Double? = nil,
      bytes: Int? = nil, durationMilliseconds: Int? = nil, statusCode: Int? = nil,
      requestedFPS: Int? = nil, jpegQuality: Double? = nil, jpegBytes: Int? = nil
    ) {
      self.width = width
      self.height = height
      self.ptsSeconds = ptsSeconds
      self.bytes = bytes
      self.durationMilliseconds = durationMilliseconds
      self.statusCode = statusCode
      self.requestedFPS = requestedFPS
      self.jpegQuality = jpegQuality
      self.jpegBytes = jpegBytes
    }

    init(buffer: CMSampleBuffer) {
      if let imageBuffer = CMSampleBufferGetImageBuffer(buffer) {
        width = CVPixelBufferGetWidth(imageBuffer)
        height = CVPixelBufferGetHeight(imageBuffer)
      } else if let format = CMSampleBufferGetFormatDescription(buffer) {
        let dimensions = CMVideoFormatDescriptionGetDimensions(format)
        width = Int(dimensions.width)
        height = Int(dimensions.height)
        bytes = CMSampleBufferGetTotalSampleSize(buffer)
      }
      let seconds = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
      if seconds.isFinite { ptsSeconds = seconds }
    }
  }

  static var currentSession: UUID? {
    #if DEBUG
    report.withLock { $0?.id }
    #else
    nil
    #endif
  }

  static func begin(_ id: UUID) {
    #if DEBUG
    report.withLock { $0 = Report(id: id) }
    #endif
  }

  static func record(
    _ event: Event, in source: Source, session: UUID?, count: Int = 1,
    sample: @autoclosure () -> Sample = Sample()
  ) {
    #if DEBUG
    guard let session, count > 0 else { return }
    report.withLock { report in
      guard let start = report?.startedAt, report?.id == session else { return }
      let elapsed = milliseconds(start.duration(to: .now))
      let key = source.rawValue + "." + event.rawValue
      let value = sample()
      report?.stages[key, default: Stage()].record(count, at: elapsed, sample: value)
      if source == .lifecycle, let transition = SceneTransition(event: event, milliseconds: elapsed) {
        if (report?.sceneTransitions.count ?? 0) < 100 {
          report?.sceneTransitions.append(transition)
        } else {
          report?.omittedSceneTransitions += 1
        }
      } else if let index = report?.sceneTransitions.indices.last, report?.omittedSceneTransitions == 0 {
        report?.sceneTransitions[index].stages[key, default: Stage()].record(
          count, at: elapsed, sample: value)
        if source == .request || event == .delegationReplyQueued || event == .delegationReplyFailed {
          let cachedAt = report?.stages["cache.cached"]?.lastMilliseconds
          if (report?.sceneTransitions[index].requests.count ?? 0) < 100 {
            report?.sceneTransitions[index].requests.append(
              RequestEvent(milliseconds: elapsed, event: key, statusCode: value.statusCode,
                cachedAtMilliseconds: event == .httpStarted ? cachedAt : nil,
                frameAgeMilliseconds: event == .httpStarted ? value.durationMilliseconds : nil,
                jpegBytes: value.jpegBytes))
          }
        }
      }
    }
    #endif
  }

  @discardableResult
  static func finish(_ id: UUID, to destination: URL? = nil) -> DispatchWorkItem? {
    #if DEBUG
    let finished = report.withLock { report -> Report? in
      guard let current = report, current.id == id else { return nil }
      report = nil
      return current
    }
    guard let finished else { return nil }
    let export = Export(
      elapsedMilliseconds: milliseconds(finished.startedAt.duration(to: .now)),
      stages: finished.stages, sceneTransitions: finished.sceneTransitions,
      omittedSceneTransitions: finished.omittedSceneTransitions)
    let write = DispatchWorkItem {
      do {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = destination ?? URL.cachesDirectory.appending(path: "iris-vision-diagnostics.json")
        try encoder.encode(export).write(to: url, options: .atomic)
      } catch {
        Logger(subsystem: "ai.glassifai", category: "VisionDiagnostics")
          .error("Could not save the vision diagnostics report")
      }
    }
    exportQueue.async(execute: write)
    return write
    #else
    return nil
    #endif
  }

  static func milliseconds(_ duration: Duration) -> Int {
    let (seconds, attoseconds) = duration.components
    return Int(seconds * 1_000 + attoseconds / 1_000_000_000_000_000)
  }

  #if DEBUG
  private static let report = OSAllocatedUnfairLock<Report?>(initialState: nil)
  private static let exportQueue = DispatchQueue(label: "ai.glassifai.vision-diagnostics")

  private struct Report: Sendable {
    let id: UUID
    let startedAt = ContinuousClock.now
    var stages: [String: Stage] = [:]
    var sceneTransitions: [SceneTransition] = []
    var omittedSceneTransitions = 0
  }

  private struct Export: Encodable, Sendable {
    let schemaVersion = 1
    let elapsedMilliseconds: Int
    let stages: [String: Stage]
    let sceneTransitions: [SceneTransition]
    let omittedSceneTransitions: Int
  }

  private struct RequestEvent: Encodable, Sendable {
    let milliseconds: Int
    let event: String
    let statusCode: Int?
    let cachedAtMilliseconds: Int?
    let frameAgeMilliseconds: Int?
    let jpegBytes: Int?
  }

  private struct SceneTransition: Encodable, Sendable {
    var stages: [String: Stage] = [:]
    var requests: [RequestEvent] = []
    let state: String
    let milliseconds: Int

    init?(event: Event, milliseconds: Int) {
      switch event {
      case .active, .inactive, .background: state = event.rawValue
      default: return nil
      }
      self.milliseconds = milliseconds
    }
  }

  private struct Stage: Encodable, Sendable {
    var count = 0
    var firstMilliseconds: Int?
    var lastMilliseconds: Int?
    var longestGapMilliseconds: Int?
    var lastWidth: Int?
    var lastHeight: Int?
    var lastStatusCode: Int?
    var totalBytes: Int?
    var lastBytes: Int?
    var maxBytes: Int?
    var lastRequestedFPS: Int?
    var lastJPEGQuality: Double?
    var resolutionCounts: [String: Int]?
    var jpegQualityCounts: [String: Int]?
    var observedFPS: Double?
    var meanBytesPerSecond: Double?
    var maxDurationMilliseconds: Int?
    var lastPTSOffsetMilliseconds: Double?
    private var firstPTSSeconds: Double?
    private var firstBytes: Int?

    enum CodingKeys: String, CodingKey {
      case lastStatusCode
      case count, firstMilliseconds, lastMilliseconds, longestGapMilliseconds
      case lastWidth, lastHeight, totalBytes, maxDurationMilliseconds, lastPTSOffsetMilliseconds
      case lastBytes, maxBytes, lastRequestedFPS, lastJPEGQuality, jpegQualityCounts
      case observedFPS, meanBytesPerSecond, resolutionCounts
    }

    mutating func record(_ count: Int, at milliseconds: Int, sample: Sample) {
      self.count += count
      if firstMilliseconds == nil {
        firstMilliseconds = milliseconds
        firstBytes = sample.bytes
      }
      if let lastMilliseconds {
        longestGapMilliseconds = max(longestGapMilliseconds ?? 0, milliseconds - lastMilliseconds)
      }
      lastMilliseconds = milliseconds
      if let width = sample.width, let height = sample.height {
        lastWidth = width
        lastHeight = height
        if resolutionCounts == nil { resolutionCounts = [:] }
        resolutionCounts?["\(width)x\(height)", default: 0] += count
      }
      if let statusCode = sample.statusCode { lastStatusCode = statusCode }
      if let requestedFPS = sample.requestedFPS { lastRequestedFPS = requestedFPS }
      if let quality = sample.jpegQuality {
        lastJPEGQuality = quality
        jpegQualityCounts = jpegQualityCounts ?? [:]
        jpegQualityCounts?[String(quality), default: 0] += count
      }
      if let bytes = sample.bytes {
        lastBytes = bytes
        maxBytes = max(maxBytes ?? 0, bytes)
        totalBytes = (totalBytes ?? 0) + bytes
      }
      if let duration = sample.durationMilliseconds {
        maxDurationMilliseconds = max(maxDurationMilliseconds ?? 0, duration)
      }
      if let pts = sample.ptsSeconds {
        let first = firstPTSSeconds ?? pts
        firstPTSSeconds = first
        lastPTSOffsetMilliseconds = (pts - first) * 1_000
        if let firstMilliseconds, milliseconds > firstMilliseconds {
          let seconds = Double(milliseconds - firstMilliseconds) / 1_000
          observedFPS = Double(self.count - 1) / seconds
          if let totalBytes, let firstBytes {
            meanBytesPerSecond = Double(totalBytes - firstBytes) / seconds
          }
        }
      }
    }
  }
  #endif
}
