import AVFoundation
import Combine
import Foundation
@preconcurrency import LiveKitWebRTC
import UIKit

@MainActor
final class GlassifAIRealtimeSession: NSObject, ObservableObject {
  enum State: Equatable {
    case disconnected
    case connecting
    case listening
    case thinking
    case speaking
    case failed(String)
  }

  @Published private(set) var state: State = .disconnected
  @Published private(set) var userTranscript = ""
  @Published private(set) var assistantCaption = ""
  @Published private(set) var isMicrophoneMuted = false
  @Published private var audioPolicy = ConversationAudioPolicy()
  @Published private(set) var audioRoute = AudioRoutePresentation(inputs: [], outputs: [])
  @Published private(set) var audioRouteMessage: String?

  var phoneOutput: PhoneAudioOutput { audioPolicy.phoneOutput }
  var onCameraCommand: ((CameraVoiceCommand) async -> Result<Bool, CameraControlError>)?

  var onCallEnded: (() -> Void)?
  var callConnected: Bool {
    #if DEBUG
    if visionReplay != nil { return isActive && state != .connecting }
    #endif
    return isActive && state != .connecting && dataChannel?.readyState == .open
  }

  var isActive: Bool {
    switch state {
    case .connecting, .listening, .thinking, .speaking: true
    case .disconnected, .failed: false
    }
  }

  private let factory = LKRTCPeerConnectionFactory()
  private var peer: LKRTCPeerConnection?
  private var sessionID = UUID()
  private var pendingPreparation: Task<Void, Error>?
  private var pendingSignaling: Task<EmbeddedCodexResult, Error>?
  private var dataChannel: LKRTCDataChannel?
  private var audioTrack: LKRTCAudioTrack?
  private var audioObservers: [NSObjectProtocol] = []
  private var ownsAudioActivation = false
  private var audioInterrupted = false
  private var preferredHFPInputID: String?
  private var visionCache = VisionFrameCache()
  private var handledHandoffs: Set<String> = []
  private var cameraVoiceAuthorization = CameraVoiceAuthorization()
  private var visionTasks: [String: Task<Void, Never>] = [:]
  private var cameraCommandTasks: [String: Task<Void, Never>] = [:]
  private var sidebandEventTask: Task<Void, Never>?
  #if DEBUG
  struct VisionReplay {
    let credentials: () -> (ChatGPTAuthTokens, [String])
    let performRequest: (URLRequest) async throws -> (Data, URLResponse)
    let completeDelegation: (String, String) -> Bool
  }

  private var visionReplay: VisionReplay?

  func beginVisionReplay(_ replay: VisionReplay) {
    precondition(state == .disconnected)
    visionReplay = replay
    state = .listening
  }

  func replayCallEvent(_ data: Data) {
    handleDataChannelData(data)
  }

  func replaySidebandEvent(_ event: [String: Any], handoffID: String) async {
    handleSidebandEvent(event)
    await visionTasks[handoffID]?.value
  }
  #endif

  private var streamingCaptionRole = ""
  private var streamingCaptionMessageId = ""
  private var streamingCaptionText = ""

  func start() async {
    guard !isActive else { return }
    let startedAt = ContinuousClock.now
    audioPolicy.phoneOutput = .speaker
    let id = UUID()
    sessionID = id
    VisionDiagnostics.begin(id)
    switch UIApplication.shared.applicationState {
    case .active: recordVisionScene(.active)
    case .inactive: recordVisionScene(.inactive)
    case .background: recordVisionScene(.background)
    @unknown default: break
    }
    state = .connecting
    userTranscript = ""
    isMicrophoneMuted = false
    assistantCaption = ""
    streamingCaptionRole = ""
    streamingCaptionMessageId = ""
    streamingCaptionText = ""

    do {
      // Finishing native cleanup from a cancelled connection precedes a retry.
      if let pendingPreparation { _ = await pendingPreparation.result }
      guard sessionID == id else { return }
      let preparation = Task { try await prepareCall(id: id) }
      pendingPreparation = preparation
      try await preparation.value
      guard sessionID == id, let peer, let channel = dataChannel else { return }
      let preparedAt = ContinuousClock.now

      let offer = try await createOffer(peer: peer, constraints: Self.offerConstraints())
      guard self.peer === peer else { return }
      try await setLocalDescription(offer, peer: peer)
      for _ in 0..<25 where peer.iceGatheringState != .complete {
        guard self.peer === peer else { return }
        try await Task.sleep(for: .milliseconds(100))
      }
      guard self.peer === peer else { return }
      let localSDP = peer.localDescription?.sdp ?? offer.sdp
      let offerReadyAt = ContinuousClock.now
      let answerSDP = try await createDirectRealtimeCall(sdp: localSDP, sessionID: id)
      guard self.peer === peer else { return }
      let answerReceivedAt = ContinuousClock.now
      let answer = LKRTCSessionDescription(type: .answer, sdp: answerSDP)
      try await setRemoteDescription(answer, peer: peer)

      for _ in 0..<100 where channel.readyState != .open {
        guard self.peer === peer else { return }
        try await Task.sleep(for: .milliseconds(100))
      }
      guard self.peer === peer else { return }
      guard channel.readyState == .open else { throw RealtimeError.connectionTimedOut }
      state = .listening
      VisionDiagnostics.record(.callConnected, in: .realtime, session: id)
      startSidebandEventLoop()
      #if DEBUG
      let connectedAt = ContinuousClock.now
      NSLog(
        "[Iris] Connection timings (seconds) total=%@ setup=%@ offer=%@ signaling=%@ channel=%@",
        String(describing: startedAt.duration(to: connectedAt)),
        String(describing: startedAt.duration(to: preparedAt)),
        String(describing: preparedAt.duration(to: offerReadyAt)),
        String(describing: offerReadyAt.duration(to: answerReceivedAt)),
        String(describing: answerReceivedAt.duration(to: connectedAt)))
      #endif
    } catch {
      guard sessionID == id else { return }
      tearDown()
      state = .failed(error.localizedDescription)
    }
  }

  // The detached task assembles the WebRTC objects and hands them to the
  // main actor before offer negotiation or UI updates.
  private struct PreparedCall: @unchecked Sendable {
    let peer: LKRTCPeerConnection
    let channel: LKRTCDataChannel
    let track: LKRTCAudioTrack
    let preferredInputID: String?
  }

  private func prepareCall(id: UUID) async throws {
    defer { pendingPreparation = nil }
    guard sessionID == id else { return }
    let policy = audioPolicy
    let factory = factory
    let prepared = try await Task.detached(priority: .userInitiated) { [self] in
      try Self.prepareNativeCall(factory: factory, delegate: self, policy: policy)
    }.value
    guard sessionID == id else {
      await Task.detached(priority: .userInitiated) {
        prepared.peer.delegate = nil
        prepared.peer.close()
        Self.deactivateAudio(preferredInputID: prepared.preferredInputID)
      }.value
      return
    }

    peer = prepared.peer
    audioTrack = prepared.track
    prepared.track.isEnabled = !isMicrophoneMuted
    dataChannel = prepared.channel
    prepared.channel.delegate = self
    preferredHFPInputID = prepared.preferredInputID
    ownsAudioActivation = true
    observeAudioSession(id: id)
    if audioPolicy == policy {
      updateAudioRoute()
    } else {
      refreshAudioRoute()
    }
  }

  private nonisolated static func offerConstraints() -> LKRTCMediaConstraints {
    LKRTCMediaConstraints(
      mandatoryConstraints: nil,
      optionalConstraints: ["DtlsSrtpKeyAgreement": "true"])
  }

  private nonisolated static func prepareNativeCall(
    factory: LKRTCPeerConnectionFactory,
    delegate: LKRTCPeerConnectionDelegate,
    policy: ConversationAudioPolicy
  ) throws -> PreparedCall {
    let configuration = LKRTCConfiguration()
    configuration.sdpSemantics = .unifiedPlan
    configuration.bundlePolicy = .maxBundle
    // Signaling sends one offer with the gathered candidates and has no trickle path.
    configuration.continualGatheringPolicy = .gatherOnce
    guard
      let peer = factory.peerConnection(
        with: configuration,
        constraints: Self.offerConstraints(),
        delegate: delegate)
    else {
      throw RealtimeError.peerCreationFailed
    }
    var prepared = false
    defer {
      if !prepared {
        peer.delegate = nil
        peer.close()
      }
    }

    let audioConstraints = LKRTCMediaConstraints(
      mandatoryConstraints: [
        "googEchoCancellation": "true",
        "googAutoGainControl": "true",
        "googNoiseSuppression": "true",
      ],
      optionalConstraints: nil)
    let source = factory.audioSource(with: audioConstraints)
    let audioTrack = factory.audioTrack(with: source, trackId: "glassifai-audio")
    guard peer.add(audioTrack, streamIds: ["glassifai"]) != nil else {
      throw RealtimeError.audioTrackFailed
    }

    let videoTransceiver = LKRTCRtpTransceiverInit()
    videoTransceiver.direction = .sendOnly
    guard peer.addTransceiver(of: .video, init: videoTransceiver) != nil else {
      throw RealtimeError.peerCreationFailed
    }

    let channelConfiguration = LKRTCDataChannelConfiguration()
    channelConfiguration.isOrdered = true
    channelConfiguration.isNegotiated = true
    channelConfiguration.channelId = 0
    guard let channel = peer.dataChannel(forLabel: "", configuration: channelConfiguration) else {
      throw RealtimeError.dataChannelFailed
    }
    var preferredInputID: String?
    try activateAudio(policy: policy, preferredInputID: &preferredInputID)
    prepared = true
    return PreparedCall(
      peer: peer, channel: channel, track: audioTrack,
      preferredInputID: preferredInputID)
  }

  func stop() async {
    sendEvent(["type": "session.close"])
    tearDown()
    state = .disconnected
  }

  func recordVisionScene(_ event: VisionDiagnostics.Event) {
    VisionDiagnostics.record(event, in: .lifecycle, session: sessionID)
  }

  func submitVisionJPEG(_ jpeg: Data, diagnostics: UUID?, at date: Date = Date()) {
    let cached = visionCache.submit(jpeg, at: date)
    VisionDiagnostics.record(cached ? .cached : .jpegOversize, in: .cache, session: diagnostics)
  }

  func clearVision(inBackground: Bool = false) {
    visionCache.inBackground = inBackground
    visionCache.clear()
    VisionDiagnostics.record(.cacheInvalidated, in: .cache, session: sessionID)
    let requests = visionTasks
    visionTasks.removeAll()
    VisionDiagnostics.record(.cancelled, in: .request, session: sessionID, count: requests.count)
    for (id, task) in requests {
      task.cancel()
      sendDelegationContext(
        "The camera view is no longer available. Do not use it for this answer.", handoffId: id)
    }
  }

  func stopSpeaking() {
    sendEvent([
      "type": "action_request",
      "payload": ["action": "stop_speaking"],
    ])
    if isActive { state = .listening }
  }

  func toggleMicrophoneMuted() {
    guard isActive else { return }
    isMicrophoneMuted.toggle()
    audioTrack?.isEnabled = !isMicrophoneMuted
  }

  private func createDirectRealtimeCall(sdp: String, sessionID id: UUID) async throws -> String {
    let tokens = try await ChatGPTAuthSession.shared.freshTokens()
    // The native bridge has one sideband slot. Let an abandoned request return
    // before creating the next one.
    if let pendingSignaling { _ = await pendingSignaling.result }
    guard sessionID == id else { throw CancellationError() }
    let signaling = Task { try await EmbeddedCodexBridge.startRealtime(tokens: tokens, sdp: sdp) }
    pendingSignaling = signaling
    let response = await signaling.result
    try Task.checkCancellation()
    guard sessionID == id else { throw CancellationError() }
    pendingSignaling = nil
    let result = try response.get()
    guard result.ok, let answer = result.sdp,
      answer.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("v=0")
    else {
      throw RealtimeError.signalingFailed(
        "Embedded Codex could not start ChatGPT Live. \(result.error ?? "Unknown error")")
    }
    return answer
  }

  private func startSidebandEventLoop() {
    sidebandEventTask?.cancel()
    sidebandEventTask = Task { [weak self] in
      guard let id = self?.sessionID else { return }
      var ticks = 0
      var wasConnected = false
      while !Task.isCancelled {
        while let event = EmbeddedCodexBridge.nextSidebandEvent() {
          self?.handleSidebandEvent(event)
        }
        if ticks.isMultiple(of: 10) {
          let status = EmbeddedCodexBridge.sidebandStatus()
          if !wasConnected, ["connected", "delegation received", "delegation sent"].contains(status) {
            wasConnected = true
            VisionDiagnostics.record(.sidebandReady, in: .realtime, session: id)
          }
          if status.contains("failed") || status.hasPrefix("server error")
            || status == "server closed"
          {
            let statusCode = status.range(of: #"\b[45][0-9]{2}(?=\s|$)"#, options: .regularExpression)
              .flatMap { Int(status[$0]) }
            VisionDiagnostics.record(.sidebandClosed, in: .realtime, session: id,
              sample: .init(statusCode: statusCode))
            NSLog("[GlassifAI] Realtime client delegation channel closed")
            return
          }
        }
        ticks += 1
        try? await Task.sleep(nanoseconds: 100_000_000)
      }
    }
  }

  private func handleSidebandEvent(_ event: [String: Any]) {
    if event["type"] as? String == "user_turn.completed",
      let transcript = event["transcript"] as? String
    {
      VisionDiagnostics.record(.sidebandUserTurn, in: .realtime, session: sessionID)
      cameraVoiceAuthorization.recordUserTurn(transcript)
    } else {
      handleDelegation(event)
    }
  }

  private func handleDelegation(_ event: [String: Any]) {
    guard isActive, state != .connecting,
      let item = event["item"] as? [String: Any],
      item["type"] as? String == "delegation",
      item["target"] as? String == "client",
      let handoffId = item["id"] as? String,
      handledHandoffs.insert(handoffId).inserted
    else { return }
    let content = item["content"] as? [[String: Any]] ?? []
    let question = content.compactMap { entry -> String? in
      guard entry["type"] as? String == "input_text" else { return nil }
      return entry["text"] as? String
    }.joined(separator: " ")
    let id = sessionID
    if let command = CameraVoiceCommand(transcript: question) {
      cameraCommandTasks[handoffId] = Task { [weak self] in
        guard let self, !Task.isCancelled, self.sessionID == id else { return }
        defer {
          if self.sessionID == id { self.cameraCommandTasks[handoffId] = nil }
        }
        guard await self.authorizeCameraCommand(command) else {
          if !Task.isCancelled, self.isActive {
            self.sendDelegationContext(
              "The camera command could not be verified. Ask for a direct command or suggest the in-app camera control.",
              handoffId: handoffId)
          }
          return
        }
        let result = await self.onCameraCommand?(command)
        guard !Task.isCancelled, self.isActive else { return }
        let message: String
        switch result {
        case .success(true): message = "The camera is on. Confirm in the user's language."
        case .success(false): message = "The camera is off. Confirm in the user's language."
        case .failure(let error): message = "The camera command failed: \(error.message)"
        case nil: message = "The camera command failed. Camera controls are unavailable."
        }
        self.sendDelegationContext(message, handoffId: handoffId)
      }
      return
    }

    let generation = visionCache.generation
    VisionDiagnostics.record(.requested, in: .request, session: id)
    visionTasks[handoffId] = Task { [weak self] in
      guard let self, !Task.isCancelled, self.sessionID == id else { return }
      defer {
        if self.sessionID == id { self.visionTasks[handoffId] = nil }
      }
      let result: String
      do {
        result = try await self.inspectCurrentView(
          question: question, generation: generation, diagnostics: id)
      } catch {
        result = "I could not inspect the current view. Ask the user to try again."
      }
      guard !Task.isCancelled, self.visionCache.generation == generation, self.isActive else {
        return
      }
      self.sendDelegationContext(result, handoffId: handoffId)
    }
  }

  private func authorizeCameraCommand(_ command: CameraVoiceCommand) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(2)
    while !Task.isCancelled, isActive, ContinuousClock.now < deadline {
      if cameraVoiceAuthorization.consume(command) { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return false
  }

  private func sendDelegationContext(_ text: String, handoffId: String) {
    #if DEBUG
    if let visionReplay {
      _ = visionReplay.completeDelegation(handoffId, text)
      return
    }
    #endif
    let queued = EmbeddedCodexBridge.completeDelegation(handoffId: handoffId, text: text)
    VisionDiagnostics.record(queued ? .delegationReplyQueued : .delegationReplyFailed,
      in: .realtime, session: sessionID)
    if !queued {
      NSLog("[GlassifAI] Could not return client delegation")
    }
  }

  private func inspectCurrentView(
    question: String, generation: UUID, diagnostics: UUID
  ) async throws -> String {
    let startedAt = ContinuousClock.now
    var outcome: VisionDiagnostics.Event = .noFreshFrame
    defer {
      if !Task.isCancelled {
        VisionDiagnostics.record(
          outcome, in: .request, session: diagnostics,
          sample: .init(durationMilliseconds: VisionDiagnostics.milliseconds(startedAt.duration(to: .now))))
      }
    }
    guard visionCache.generation == generation, visionCache.freshJPEG() != nil else {
      return "No fresh camera frame is available. Ask the user to point the camera and try again."
    }
    outcome = .authFailed
    let (tokens, available) = try await visionCredentials()
    outcome = .noModel
    guard let model = available.first(where: { $0 == "gpt-5.6-sol" }) ?? available.first else {
      throw RealtimeError.noModel
    }
    outcome = .preparationFailed
    var components = URLComponents(
      url: ChatGPTAPI.codexBase.appending(path: "responses"),
      resolvingAgainstBaseURL: false)!
    components.queryItems = [URLQueryItem(name: "client_version", value: ChatGPTAPI.clientVersion)]
    guard let url = components.url else { throw RealtimeError.invalidResponse }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 45
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
    for (name, value) in try ChatGPTAPI.codexHeaders(tokens: tokens) {
      request.setValue(value, forHTTPHeaderField: name)
    }
    try Task.checkCancellation()
    guard visionCache.generation == generation, let jpeg = visionCache.freshJPEG() else {
      outcome = .frameInvalidated
      throw CancellationError()
    }
    let requestBody = try makeVisionBody(jpeg: jpeg, question: question, model: model)
    request.httpBody = requestBody
    VisionDiagnostics.record(
      .httpStarted, in: .request, session: diagnostics, sample: .init(
        bytes: requestBody.count,
        durationMilliseconds: visionCache.receivedAt.map { Int(Date().timeIntervalSince($0) * 1_000) },
        jpegBytes: jpeg.count))
    outcome = .httpFailed
    let (data, response) = try await performVisionRequest(request)
    guard let http = response as? HTTPURLResponse else { throw RealtimeError.visionFailed }
    VisionDiagnostics.record(.httpResponse, in: .request, session: diagnostics,
      sample: .init(statusCode: http.statusCode))
    guard (200..<300).contains(http.statusCode) else { throw RealtimeError.visionFailed }
    outcome = .invalidResponse
    guard let body = String(data: data, encoding: .utf8) else { throw RealtimeError.visionFailed }
    let text = Self.parseResponsesText(body).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw RealtimeError.visionFailed }
    outcome = .completed
    return String(text.prefix(2_000))
  }

  private func visionCredentials() async throws -> (ChatGPTAuthTokens, [String]) {
    #if DEBUG
    if let visionReplay { return visionReplay.credentials() }
    #endif
    let tokens = try await ChatGPTAuthSession.shared.freshTokens()
    return (tokens, ChatGPTAuthSession.shared.availableModels)
  }

  private func performVisionRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
    #if DEBUG
    if let visionReplay { return try await visionReplay.performRequest(request) }
    #endif
    return try await URLSession.shared.data(for: request)
  }

  private func makeVisionBody(jpeg: Data, question: String, model: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
      "model": model,
      "stream": true,
      "store": false,
      "instructions":
        "You are Iris visual perception. Answer only from the current image, briefly and concretely. "
        + "State uncertainty instead of guessing.",
      "reasoning": ["effort": "low", "summary": "auto"],
      "text": ["verbosity": "low"],
      "include": ["reasoning.encrypted_content"],
      "input": [
        [
          "role": "user",
          "content": [
            [
              "type": "input_text",
              "text": question.isEmpty ? "Describe the current view." : question,
            ],
            [
              "type": "input_image",
              "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
            ],
          ],
        ]
      ],
    ])
  }

  private func endCameraUse() {
    onCallEnded?()
    visionCache.clear()
  }

  private func tearDown() {
    VisionDiagnostics.record(.cancelled, in: .request, session: sessionID, count: visionTasks.count)
    for task in visionTasks.values { task.cancel() }
    visionTasks.removeAll()
    for task in cameraCommandTasks.values { task.cancel() }
    cameraCommandTasks.removeAll()
    endCameraUse()
    VisionDiagnostics.finish(sessionID)
    sessionID = UUID()
    handledHandoffs.removeAll()
    cameraVoiceAuthorization = .init()
    sidebandEventTask?.cancel()
    sidebandEventTask = nil
    isMicrophoneMuted = false
    EmbeddedCodexBridge.closeRealtime()
    dataChannel?.delegate = nil
    dataChannel?.close()
    dataChannel = nil
    audioTrack?.isEnabled = false
    audioTrack = nil
    peer?.delegate = nil
    peer?.close()
    peer = nil
    stopManagingAudio()
  }

  func selectAudioSource(_ source: CaptureSource) {
    guard audioPolicy.source != source else { return }
    audioPolicy.source = source
    refreshAudioRoute()
  }

  func selectPhoneOutput(_ output: PhoneAudioOutput) {
    guard isActive, state != .connecting, audioPolicy.source == .iPhoneCamera else { return }
    if audioPolicy.phoneOutput != output { audioPolicy.phoneOutput = output }
    refreshAudioRoute()
  }

  private nonisolated static func categoryOptions(
    for session: AVAudioSession, policy: ConversationAudioPolicy
  ) -> AVAudioSession.CategoryOptions {
    var options: AVAudioSession.CategoryOptions = [.mixWithOthers]
    if #available(iOS 26.0, *) {
      options.insert(.allowBluetoothHFP)
    } else {
      options.insert(.allowBluetooth)
    }
    let hasExternalRoute =
      session.currentRoute.outputs.contains {
        $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver
      } || (session.availableInputs?.contains { $0.portType != .builtInMic } ?? false)
    if policy.defaultsToSpeaker(hasExternalRoute: hasExternalRoute) {
      options.insert(.defaultToSpeaker)
    }
    return options
  }

  private nonisolated static func activateAudio(
    policy: ConversationAudioPolicy, preferredInputID: inout String?
  ) throws {
    let rtc = LKRTCAudioSession.sharedInstance()
    rtc.lockForConfiguration()
    defer { rtc.unlockForConfiguration() }
    do {
      try applyAudioPolicy(policy, rtc, preferredInputID: &preferredInputID)
      try rtc.setActive(true)
    } catch {
      try? clearPreferredHFP(rtc, preferredInputID: &preferredInputID)
      throw error
    }
  }

  private func observeAudioSession(id: UUID) {
    let session = LKRTCAudioSession.sharedInstance().session
    let center = NotificationCenter.default
    for name in [
      AVAudioSession.routeChangeNotification, AVAudioSession.interruptionNotification,
      AVAudioSession.mediaServicesWereResetNotification,
    ] {
      let observer = center.addObserver(forName: name, object: session, queue: nil) {
        [weak self] notification in
        let interruption = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
          .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
        Task { @MainActor in
          guard let self, self.sessionID == id, self.ownsAudioActivation else { return }
          if let interruption { self.audioInterrupted = interruption == .began }
          self.refreshAudioRoute()
        }
      }
      audioObservers.append(observer)
    }
  }

  func refreshAudioRoute() {
    var errorMessage: String?
    if ownsAudioActivation, !audioInterrupted {
      let rtc = LKRTCAudioSession.sharedInstance()
      rtc.lockForConfiguration()
      defer { rtc.unlockForConfiguration() }
      do {
        try Self.applyAudioPolicy(audioPolicy, rtc, preferredInputID: &preferredHFPInputID)
      } catch {
        NSLog("[GlassifAI] Audio route update failed: %@", error.localizedDescription)
        errorMessage =
          "Could not apply the audio preference. Check the current route and try again."
      }
    }
    updateAudioRoute(errorMessage: errorMessage)
  }

  private func updateAudioRoute(errorMessage: String? = nil) {
    let route = AVAudioSession.sharedInstance().currentRoute
    let actual = AudioRoutePresentation(
      inputs: route.inputs.map(\.portName), outputs: route.outputs.map(\.portName))
    if audioRoute != actual { audioRoute = actual }
    let hasHFP = route.inputs.contains { $0.portType == .bluetoothHFP }
    let message =
      errorMessage
      ?? (ownsAudioActivation && audioPolicy.prefersBluetoothHFP && !hasHFP
        ? "Glasses Bluetooth audio is unavailable. Connect them in iPhone Bluetooth settings or use iPhone mode."
        : nil)
    if audioRouteMessage != message { audioRouteMessage = message }
  }

  // Use the same configuration lock and template as WebRTC's voice I/O unit.
  private nonisolated static func applyAudioPolicy(
    _ policy: ConversationAudioPolicy, _ rtc: LKRTCAudioSession, preferredInputID: inout String?
  ) throws {
    let session = rtc.session
    let options = categoryOptions(for: session, policy: policy)
    let configuration = LKRTCAudioSessionConfiguration.webRTC()
    let category = AVAudioSession.Category.playAndRecord
    let mode = AVAudioSession.Mode.voiceChat
    if session.category != category || session.mode != mode || session.categoryOptions != options {
      try rtc.setCategory(category, mode: mode, options: options)
    }
    if configuration.category != category.rawValue || configuration.mode != mode.rawValue
      || configuration.categoryOptions != options
    {
      configuration.category = category.rawValue
      configuration.mode = mode.rawValue
      configuration.categoryOptions = options
      LKRTCAudioSessionConfiguration.setWebRTC(configuration)
    }
    if !policy.prefersBluetoothHFP {
      try clearPreferredHFP(rtc, preferredInputID: &preferredInputID)
    } else if let input = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }),
      !session.currentRoute.inputs.contains(where: { $0.portType == .bluetoothHFP }),
      session.preferredInput?.uid != input.uid
    {
      try rtc.setPreferredInput(input)
      preferredInputID = input.uid
    }
  }

  private nonisolated static func clearPreferredHFP(
    _ rtc: LKRTCAudioSession, preferredInputID: inout String?
  ) throws {
    if let uid = preferredInputID, rtc.session.preferredInput?.uid == uid {
      // WebRTC's wrapper declares its argument nonnull. Clear through the
      // underlying session while holding the same WebRTC configuration lock.
      try rtc.session.setPreferredInput(nil)
    }
    preferredInputID = nil
  }

  private nonisolated static func deactivateAudio(preferredInputID: String?) {
    var preferredInputID = preferredInputID
    let rtc = LKRTCAudioSession.sharedInstance()
    rtc.lockForConfiguration()
    defer { rtc.unlockForConfiguration() }
    try? clearPreferredHFP(rtc, preferredInputID: &preferredInputID)
    try? rtc.setActive(false)
  }

  private func stopManagingAudio() {
    for observer in audioObservers { NotificationCenter.default.removeObserver(observer) }
    audioObservers.removeAll()
    audioInterrupted = false
    if ownsAudioActivation {
      ownsAudioActivation = false
      Self.deactivateAudio(preferredInputID: preferredHFPInputID)
      preferredHFPInputID = nil
    }
    updateAudioRoute()
  }

  private func createOffer(
    peer: LKRTCPeerConnection,
    constraints: LKRTCMediaConstraints
  ) async throws -> LKRTCSessionDescription {
    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<LKRTCSessionDescription, Error>) in
      peer.offer(for: constraints) { description, error in
        if let description {
          continuation.resume(returning: description)
        } else {
          continuation.resume(throwing: error ?? RealtimeError.offerFailed)
        }
      }
    }
  }

  private func setLocalDescription(
    _ description: LKRTCSessionDescription,
    peer: LKRTCPeerConnection
  ) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      peer.setLocalDescription(description) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  private func setRemoteDescription(
    _ description: LKRTCSessionDescription,
    peer: LKRTCPeerConnection
  ) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      peer.setRemoteDescription(description) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  private func sendEvent(_ event: [String: Any]) {
    guard let dataChannel, dataChannel.readyState == .open,
      let inner = try? JSONSerialization.data(withJSONObject: event),
      let innerText = String(data: inner, encoding: .utf8),
      let outer = try? JSONSerialization.data(withJSONObject: [
        "type": "data_message",
        "data": innerText,
      ])
    else { return }
    _ = dataChannel.sendData(LKRTCDataBuffer(data: outer, isBinary: false))
  }

  private func handleDataChannelData(_ data: Data) {
    guard var value = try? JSONSerialization.jsonObject(with: data) else { return }
    for _ in 0..<4 {
      if let text = value as? String, let nested = text.data(using: .utf8),
        let decoded = try? JSONSerialization.jsonObject(with: nested)
      {
        value = decoded
      } else if let envelope = value as? [String: Any],
        envelope["type"] as? String == "data_message",
        let nested = envelope["data"] as? String,
        let nestedData = nested.data(using: .utf8),
        let decoded = try? JSONSerialization.jsonObject(with: nestedData)
      {
        value = decoded
      } else {
        break
      }
    }
    guard let event = value as? [String: Any], let type = event["type"] as? String else { return }
    let payload = event["payload"] as? [String: Any] ?? event
    switch type {
    case "chat_message_delta":
      applyChatMessageDelta(event: event, payload: payload)
    case "session.started", "session.updated":
      state = .listening
    case "state_update":
      if let next = payload["new_state"] as? String { applyLegacyState(next) }
    case "input_transcript.added":
      if let text = (event["item"] as? [String: Any])?["text"] as? String {
        userTranscript += text
      }
    case "output_transcript.added":
      if let text = (event["item"] as? [String: Any])?["text"] as? String {
        assistantCaption += text
        state = .speaking
      }
    case "turn.done":
      if let turn = event["turn"] as? [String: Any],
        let role = turn["role"] as? String,
        let text = turn["transcript"] as? String
      {
        if role == "user" {
          userTranscript = text
          state = .thinking
        }
        if role == "assistant" {
          assistantCaption = text
          state = .listening
        }
      }
    case "delegation.created":
      state = .thinking
    // Wait for the sideband copy, which includes the sourced input transcript.
    case "user_transcription_text":
      let text = (payload["text"] ?? payload["transcript"]) as? String ?? userTranscript
      userTranscript = text
    case "live_captioning_text":
      assistantCaption = (payload["text"] ?? payload["transcript"]) as? String ?? assistantCaption
    case "error":
      endCameraUse()
      state = .failed((event["message"] as? String) ?? "ChatGPT Live reported an error.")
    case "goodbye", "close_ready":
      Task { await stop() }
    default:
      break
    }
  }

  private func applyChatMessageDelta(
    event: [String: Any],
    payload: [String: Any]
  ) {
    let source = payload["type"] as? String == "chat_message_delta" ? payload : event
    let delta =
      source["delta"] as? [String: Any]
      ?? (source["payload"] as? [String: Any])?["delta"] as? [String: Any]
      ?? [:]
    if let value = delta["v"] as? [String: Any],
      let message = value["message"] as? [String: Any]
    {
      let parts = (message["content"] as? [String: Any])?["parts"] as? [Any] ?? []
      var role = (message["author"] as? [String: Any])?["role"] as? String ?? ""
      if role != "user" && role != "assistant" {
        for case let part as [String: Any] in parts
        where part["content_type"] as? String == "audio_transcription" {
          if part["direction"] as? String == "in" { role = "user" }
          if part["direction"] as? String == "out" { role = "assistant" }
        }
      }
      guard role == "user" || role == "assistant" else { return }
      let text = parts.compactMap { part -> String? in
        if let text = part as? String { return text }
        guard let part = part as? [String: Any] else { return nil }
        return part["text"] as? String
          ?? part["content"] as? String
          ?? part["transcript"] as? String
      }.joined(separator: "\n")
      streamingCaptionRole = role
      streamingCaptionMessageId = message["id"] as? String ?? streamingCaptionMessageId
      streamingCaptionText = text
    } else if let operations = delta["v"] as? [[String: Any]],
      !streamingCaptionRole.isEmpty
    {
      for operation in operations
      where operation["o"] as? String == "append" {
        let path = operation["p"] as? String ?? ""
        guard
          path.range(of: #"^/message/content/parts/\d+/text$"#, options: .regularExpression) != nil
        else {
          continue
        }
        streamingCaptionText += operation["v"] as? String ?? ""
      }
    }
    guard !streamingCaptionText.isEmpty else { return }
    if streamingCaptionRole == "user" {
      userTranscript = streamingCaptionText
    } else if streamingCaptionRole == "assistant" {
      assistantCaption = streamingCaptionText
      state = .speaking
    }
  }
  private func applyLegacyState(_ next: String) {
    switch next {
    case "listening", "listening_intently", "connected", "idle": state = .listening
    case "thinking": state = .thinking
    case "speaking": state = .speaking
    case "halted":
      endCameraUse()
      state = .disconnected
    default: break
    }
  }

  private static func parseResponsesText(_ body: String) -> String {
    let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.hasPrefix("data:") && !trimmed.hasPrefix("event:") {
      guard let data = body.data(using: .utf8),
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
      else { return "" }
      return json["output_text"] as? String ?? ""
    }
    var output = ""
    for line in body.split(separator: "\n") where line.hasPrefix("data:") {
      let raw = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
      guard raw != "[DONE]", let data = raw.data(using: .utf8),
        let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
      else { continue }
      if event["type"] as? String == "response.output_text.delta",
        let delta = event["delta"] as? String
      {
        output += delta
      }
    }
    return output
  }

}

extension GlassifAIRealtimeSession: LKRTCPeerConnectionDelegate {
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream
  ) {}
  nonisolated func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState
  ) {
    if newState == .failed || newState == .closed {
      Task { @MainActor in
        guard peer === peerConnection else { return }
        tearDown()
        state = .failed("The voice connection was interrupted. Tap to reconnect.")
      }
    }
  }
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]
  ) {}
  nonisolated func peerConnection(
    _ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel
  ) {}
}

extension GlassifAIRealtimeSession: LKRTCDataChannelDelegate {
  nonisolated func dataChannelDidChangeState(_ dataChannel: LKRTCDataChannel) {
    guard dataChannel.readyState == .closed else { return }
    Task { @MainActor in
      guard self.dataChannel === dataChannel else { return }
      endCameraUse()
    }
  }
  nonisolated func dataChannel(
    _ dataChannel: LKRTCDataChannel, didReceiveMessageWith buffer: LKRTCDataBuffer
  ) {
    let data = buffer.data
    Task { @MainActor in
      guard self.dataChannel === dataChannel else { return }
      handleDataChannelData(data)
    }
  }
}

private enum RealtimeError: LocalizedError {
  case peerCreationFailed
  case audioTrackFailed
  case dataChannelFailed
  case offerFailed
  case invalidResponse
  case connectionTimedOut
  case noModel
  case visionFailed
  case signalingFailed(String)

  var errorDescription: String? {
    switch self {
    case .peerCreationFailed: "The voice connection could not be created."
    case .audioTrackFailed: "The microphone could not join the voice connection."
    case .dataChannelFailed: "The ChatGPT event channel could not be created."
    case .offerFailed: "The iPhone could not create a voice offer."
    case .invalidResponse: "ChatGPT returned an invalid response."
    case .connectionTimedOut: "ChatGPT took too long to connect."
    case .noModel: "No compatible ChatGPT model is available."
    case .visionFailed: "The current view could not be inspected."
    case .signalingFailed(let message): message
    }
  }
}
