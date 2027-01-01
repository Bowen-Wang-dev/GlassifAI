import Foundation
import Observation

/// The two capture drivers share this serial, main-actor lifecycle.
@MainActor @Observable
final class CameraControls {
  enum State: Equatable {
    case off, starting, on, paused, stopping
    case failed(String)
  }

  private(set) var state: State = .off
  private(set) var wantsCamera = false
  private(set) var source: CaptureSource = .iPhoneCamera
  @ObservationIgnored var start: ((CaptureSource, UUID) async -> String?)?
  @ObservationIgnored var stop: ((CaptureSource) async -> String?)?
  @ObservationIgnored var invalidateVision: (() -> Void)?
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var capture: (source: CaptureSource, id: UUID)?
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var failure: String?
  @ObservationIgnored private(set) var inBackground = false

  var needsStopRetry: Bool {
    guard case .failed = state else { return false }
    return capture != nil
  }

  func select(_ source: CaptureSource) {
    guard source != self.source else { return }
    self.source = source
    request(false)
  }

  func setBackground(_ background: Bool, callConnected: Bool = false) {
    let changed = background != inBackground
    inBackground = background
    guard wantsCamera else { return }
    if background && (source != .glasses || !callConnected || (state != .on && state != .paused)) {
      request(false)
    } else if changed {
      // Keep the live stream, but require a frame received on this side of the transition.
      invalidateVision?()
    }
  }

  func captureFailed(_ source: CaptureSource, id: UUID?, message: String) {
    guard source == self.source, wantsCamera, id == nil || id == generation else { return }
    request(false, failure: message)
  }

  func allowsCapture(_ source: CaptureSource, id: UUID) -> Bool {
    wantsCamera && self.source == source && generation == id
  }

  func setPaused(_ paused: Bool, id: UUID) {
    guard wantsCamera, generation == id else { return }
    if paused, state == .on {
      state = .paused
      invalidateVision?()
    } else if !paused, state == .paused {
      state = .on
    }
  }

  func acceptsFrame(_ id: UUID) -> Bool {
    wantsCamera && state == .on && generation == id
  }

  func request(_ enabled: Bool, failure: String? = nil) {
    if enabled, !wantsCamera, inBackground {
      request(false, failure: "Return to Iris to turn on the camera.")
      return
    }
    if enabled == wantsCamera, failure == nil,
      enabled || state == .off || state == .stopping
    {
      return
    }
    guard wantsCamera != enabled || (!enabled && state != .off) else {
      if let failure { state = .failed(failure) }
      return
    }
    wantsCamera = enabled
    self.failure = failure
    generation = UUID()
    invalidateVision?()
    state = capture == nil && enabled ? .starting : .stopping
    if worker == nil { worker = Task { await reconcile() } }
  }

  /// Await the same worker used by the UI. An overridden request reports failure.
  func setEnabled(_ enabled: Bool) async -> Result<Bool, CameraControlError> {
    request(enabled)
    let id = generation
    await worker?.value
    if enabled, state == .paused {
      return .failure(
        .init(
          message:
            "The glasses camera is paused. Resume it on the glasses or turn it off and back on."))
    }
    if case .failed(let message) = state { return .failure(.init(message: message)) }
    guard id == generation, enabled ? state == .on : state == .off else {
      return .failure(.init(message: "The camera request changed before it completed."))
    }
    return .success(enabled)
  }

  private func reconcile() async {
    defer { worker = nil }
    while true {
      if let capture, !allowsCapture(capture.source, id: capture.id) {
        state = .stopping
        let error = await stop?(capture.source)
        if let error {
          wantsCamera = false
          state = .failed(error)
          return
        }
        self.capture = nil
      } else if wantsCamera, capture == nil {
        state = .starting
        let id = generation
        let source = self.source
        capture = (source, id)
        let error: String?
        if let start {
          error = await start(source, id)
        } else {
          error = "Camera controls are unavailable."
        }
        guard allowsCapture(source, id: id) else { continue }
        if let error { request(false, failure: error) } else { state = .on }
      } else {
        if !wantsCamera { state = failure.map(State.failed) ?? .off }
        return
      }
    }
  }
}

struct CameraControlError: Error {
  let message: String
}

enum CameraVoiceCommand: Equatable {
  case enable, disable

  init?(transcript: String) {
    let command = transcript.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(
      separator: " "
    )
    .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!。！")))
    switch command {
    case "turn on the camera", "please turn on the camera", "enable vision", "please enable vision",
      "打开摄像头", "请打开摄像头", "开启视觉", "请开启视觉", "打開攝像頭", "開啟視覺":
      self = .enable
    case "turn off the camera", "please turn off the camera", "disable vision",
      "please disable vision",
      "关闭摄像头", "请关闭摄像头", "关闭视觉", "请关闭视觉", "關閉攝像頭", "關閉視覺":
      self = .disable
    default:
      return nil
    }
  }

  var enabled: Bool { self == .enable }
}

struct VisionFrameCache {
  private(set) var generation = UUID()
  private var jpeg: Data?
  private(set) var receivedAt: Date?
  var inBackground = false

  @discardableResult
  mutating func submit(_ jpeg: Data, at date: Date = Date()) -> Bool {
    guard jpeg.count <= VisionJPEG.byteBudget else { return false }
    self.jpeg = jpeg
    receivedAt = date
    return true
  }

  mutating func clear() {
    generation = UUID()
    jpeg = nil
    receivedAt = nil
  }

  func freshJPEG(at date: Date = Date()) -> Data? {
    guard let receivedAt, (0...(inBackground ? 3.0 : 10.0)).contains(date.timeIntervalSince(receivedAt))
    else { return nil }
    return jpeg
  }
}

/// A delegation alone cannot prove the user requested a change.
struct CameraVoiceAuthorization {
  private var pending: (CameraVoiceCommand, ContinuousClock.Instant)?

  mutating func recordUserTurn(_ transcript: String, now: ContinuousClock.Instant = .now) {
    pending = CameraVoiceCommand(transcript: transcript).map { ($0, now + .seconds(5)) }
  }

  mutating func consume(_ command: CameraVoiceCommand, now: ContinuousClock.Instant = .now) -> Bool
  {
    guard let pending, pending.0 == command, now <= pending.1 else { return false }
    self.pending = nil
    return true
  }
}
