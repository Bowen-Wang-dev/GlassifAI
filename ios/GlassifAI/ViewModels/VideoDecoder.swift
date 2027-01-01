/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 * All rights reserved.
 *
 * This source code is licensed under the license found in the
 * LICENSE file in the root directory of this source tree.
 */

@preconcurrency import CoreMedia
import CoreImage
import UIKit
import VideoToolbox
import os

/// One serial decoder per DAT stream. Scene changes invalidate pictures, not HEVC references.
final class GlassesFramePipeline: @unchecked Sendable {
  struct Window: Sendable {
    let id = UUID()
    let background: Bool
  }

  private let window = OSAllocatedUnfairLock(initialState: Window(background: false))
  private let queue = DispatchQueue(label: "ai.glassifai.glasses.frames", qos: .userInitiated)
  private let slots = DispatchSemaphore(value: 3)
  private let discontinuity = OSAllocatedUnfairLock(initialState: 0)
  // Confined to queue, including reset and destruction of active decoder sessions.
  private var decoder = VideoDecoder()
  private let context = CIContext(options: [.useSoftwareRenderer: true])
  private var lastJPEG: (window: UUID, time: ContinuousClock.Instant)?
  private var lastPTS: CMTime?
  private var decodedDiscontinuity = 0

  func invalidate(background: Bool, resetStream: Bool = false) {
    window.withLock { $0 = Window(background: background) }
    if resetStream {
      queue.async { [self] in
        decoder = VideoDecoder()
        lastPTS = nil
      }
    }
  }

  func submit(
    _ buffer: CMSampleBuffer,
    deliver: @escaping @MainActor @Sendable (UIImage?, Data?, Date, UUID?) -> Void
  ) {
    let snapshot = window.withLock { $0 }
    let now = ContinuousClock.now
    let date = Date()
    let diagnostics = VisionDiagnostics.currentSession
    let source: VisionDiagnostics.Source = snapshot.background ? .glassesBackground : .glassesForeground
    VisionDiagnostics.record(.received, in: .glasses, session: diagnostics, sample: .init(buffer: buffer))
    VisionDiagnostics.record(.received, in: source, session: diagnostics, sample: .init(buffer: buffer))
    let compressed = CMSampleBufferGetDataBuffer(buffer) != nil
    let sequence = discontinuity.withLock { gap -> Int? in
      if slots.wait(timeout: .now()) == .success { return gap }
      if compressed { gap += 1 }
      return nil
    }
    guard let sequence else {
      VisionDiagnostics.record(.droppedBeforeProcessing, in: source, session: diagnostics)
      return
    }
    // DAT publishes an immutable sample. Retain it for the serial reader only.
    nonisolated(unsafe) let sample = buffer
    queue.async { [self] in
      let buffer = sample
      var pendingDelivery = false
      defer { if !pendingDelivery { slots.signal() } }
      let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
      // Compare across scene boundaries too. A repeated sample cannot renew the cache.
      if pts.isNumeric {
        guard lastPTS.map({ pts > $0 }) ?? true else {
          VisionDiagnostics.record(.staleFrame, in: source, session: diagnostics)
          return
        }
        lastPTS = pts
      } else if snapshot.background {
        VisionDiagnostics.record(.staleFrame, in: source, session: diagnostics)
        return
      }
      let pixel: CVPixelBuffer
      if let raw = CMSampleBufferGetImageBuffer(buffer) {
        pixel = raw
      } else if compressed {
        // A saturated queue may have dropped a reference. Restart at the next sync sample.
        if decodedDiscontinuity != sequence {
          decoder = VideoDecoder()
          decodedDiscontinuity = sequence
        }
        VisionDiagnostics.record(.decodeSubmitted, in: source, session: diagnostics)
        do {
          guard let decoded = try decoder.decode(buffer) else {
            VisionDiagnostics.record(.waitingForSync, in: source, session: diagnostics)
            return
          }
          pixel = decoded
          VisionDiagnostics.record(.decoded, in: source, session: diagnostics)
        } catch {
          VisionDiagnostics.record(.decodeFailed, in: source, session: diagnostics,
            sample: .init(statusCode: Int((error as NSError).code)))
          return
        }
      } else {
        VisionDiagnostics.record(.missingBuffer, in: source, session: diagnostics)
        return
      }

      guard window.withLock({ $0.id == snapshot.id }) else { return }
      let due = lastJPEG.map { $0.window != snapshot.id || $0.time.duration(to: now) >= .seconds(1) } ?? true
      if !due {
        VisionDiagnostics.record(.jpegThrottled, in: source, session: diagnostics)
        if snapshot.background { return }
      }
      guard let cg = VisionFrameImage.renderGlasses(pixel, in: context) else {
        VisionDiagnostics.record(.renderFailed, in: source, session: diagnostics)
        return
      }
      let image = UIImage(cgImage: cg)
      VisionDiagnostics.record(.rendered, in: source, session: diagnostics,
        sample: .init(width: cg.width, height: cg.height))
      let jpeg = due ? VisionJPEG.encode(image, source: source, session: diagnostics) : nil
      if jpeg != nil { lastJPEG = (snapshot.id, now) }
      pendingDelivery = true
      DispatchQueue.main.async { [self, jpeg] in
        defer { slots.signal() }
        guard window.withLock({ $0.id == snapshot.id }), now.duration(to: .now) <= .seconds(3) else {
          VisionDiagnostics.record(.staleFrame, in: source, session: diagnostics)
          return
        }
        deliver(snapshot.background ? nil : image, jpeg, date, diagnostics)
      }
    }
  }
}

/// VideoToolbox calls the output block synchronously with empty flags.
/// Only the output of this sample is eligible for vision, even during recovery.
private final class VideoDecoder {
  private var session: VTDecompressionSession?
  private var format: CMFormatDescription?

  deinit { reset() }

  private func reset() {
    if let session { VTDecompressionSessionInvalidate(session) }
    session = nil
    format = nil
  }

  func decode(_ buffer: CMSampleBuffer) throws -> CVPixelBuffer? {
    guard let description = CMSampleBufferGetFormatDescription(buffer) else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kVTParameterErr))
    }
    if let session, let format,
      !CMFormatDescriptionEqual(format, otherFormatDescription: description)
        || !VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: description)
    {
      reset()
    }
    if session == nil {
      let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
        as? [[CFString: Any]]
      if attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool == true { return nil }
      let spec = [kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: false]
      let attrs = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA]
      let status = VTDecompressionSessionCreate(
        allocator: kCFAllocatorDefault, formatDescription: description,
        decoderSpecification: spec as CFDictionary, imageBufferAttributes: attrs as CFDictionary,
        outputCallback: nil, decompressionSessionOut: &session)
      guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
      format = description
    }
    guard let session else { return nil }
    nonisolated(unsafe) var output: CVPixelBuffer?
    nonisolated(unsafe) var result = noErr
    let status = VTDecompressionSessionDecodeFrame(
      session, sampleBuffer: buffer, flags: [], infoFlagsOut: nil
    ) { status, _, image, _, _ in
      result = status
      if status == noErr { output = image }
    }
    guard status == noErr, result == noErr, let output else {
      reset()
      let code = status != noErr ? status : (result != noErr ? result : kVTVideoDecoderBadDataErr)
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(code))
    }
    return output
  }
}
