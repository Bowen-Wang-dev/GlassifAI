import CoreImage
import CoreMedia
import SwiftUI
import UIKit
import Vision
import XCTest

@testable import GlassifAI

@MainActor
final class VisionFrameImageTests: XCTestCase {
  func testTwoFPSRefreshesJPEGAndPreservesAllFourCorners() async throws {
    let pipeline = GlassesFramePipeline()
    let pixel = try markedFrame()
    let first = try await deliver(pixel, to: pipeline, pts: 0)
    let preview = try XCTUnwrap(first.preview?.cgImage)
    let jpeg = try XCTUnwrap(first.jpeg)
    let decoded = try XCTUnwrap(UIImage(data: jpeg))
    XCTAssertEqual(decoded.imageOrientation, .up)
    let image = try XCTUnwrap(decoded.cgImage)
    XCTAssertEqual(preview.width, 96)
    XCTAssertEqual(preview.height, 128)
    XCTAssertEqual(image.width, 96)
    XCTAssertEqual(image.height, 128)
    let points = [(5, 5), (90, 5), (5, 122), (90, 122)]
    for (index, point) in points.enumerated() {
      XCTAssertEqual(dominantColor(in: preview, x: point.0, y: point.1), index)
      XCTAssertEqual(dominantColor(in: image, x: point.0, y: point.1), index)
    }
    XCTAssertEqual(jpeg, UIImage(cgImage: preview).jpegData(compressionQuality: 1.0))

    try await Task.sleep(for: .milliseconds(500))
    let second = try await deliver(pixel, to: pipeline, pts: 1)
    XCTAssertNil(second.jpeg)
    try await Task.sleep(for: .milliseconds(500))
    let third = try await deliver(pixel, to: pipeline, pts: 2)
    var cache = VisionFrameCache()
    cache.inBackground = true
    XCTAssertTrue(cache.submit(try XCTUnwrap(third.jpeg), at: third.date))
    XCTAssertGreaterThan(third.date.timeIntervalSince(first.date), 0.9)
    XCTAssertNotNil(cache.freshJPEG(at: third.date.addingTimeInterval(0.5)))
    XCTAssertNil(cache.freshJPEG(at: third.date.addingTimeInterval(3.01)))
  }

  func testPhoneUsesCleanApertureAndGlassesKeepAllDecodedPixels() throws {
    let pixel = try markedFrame()
    let aperture = [
      kCVImageBufferCleanApertureWidthKey as String: 80,
      kCVImageBufferCleanApertureHeightKey as String: 112,
      kCVImageBufferCleanApertureHorizontalOffsetKey as String: 3,
      kCVImageBufferCleanApertureVerticalOffsetKey as String: -2,
    ]
    let context = CIContext(options: [.useSoftwareRenderer: true])
    var format: CMFormatDescription?
    XCTAssertEqual(CMVideoFormatDescriptionCreate(
      allocator: nil, codecType: kCMVideoCodecType_HEVC, width: 96, height: 128,
      extensions: [kCMFormatDescriptionExtension_CleanAperture as String: aperture] as CFDictionary,
      formatDescriptionOut: &format), noErr)
    let fromFormat = try XCTUnwrap(VisionFrameImage.renderPhone(pixel, format: format, in: context))
    CVBufferSetAttachment(pixel, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldPropagate)
    let fromPixel = try XCTUnwrap(VisionFrameImage.renderPhone(pixel, format: nil, in: context))
    let full = try XCTUnwrap(VisionFrameImage.renderGlasses(pixel, in: context))
    XCTAssertEqual(full.width, 96)
    XCTAssertEqual(full.height, 128)
    for image in [fromFormat, fromPixel] {
      XCTAssertEqual(image.width, 80)
      XCTAssertEqual(image.height, 112)
      XCTAssertEqual(dominantColor(in: image, x: 5, y: 5), 0)
      XCTAssertEqual(dominantColor(in: image, x: 75, y: 105), 3)
    }
  }

  func testBudgetBoundsAttemptsAndReturnsExactBytes() throws {
    let oversized = Data(count: VisionJPEG.byteBudget + 1)
    let withinBudget = Data(repeating: 0xCC, count: VisionJPEG.byteBudget)
    var attempts: [CGFloat] = []
    let result = VisionJPEG.fit(qualityPercent: 92) { quality in
      attempts.append(quality)
      return quality == 0.75 ? withinBudget : oversized
    }
    XCTAssertEqual(attempts, [0.92, 0.85, 0.75])
    XCTAssertEqual(try result.get().data, withinBudget)
    XCTAssertEqual(try result.get().quality, 0.75)
    attempts.removeAll()
    let failure = VisionJPEG.fit(qualityPercent: 100) { quality in
      attempts.append(quality)
      return oversized
    }
    XCTAssertEqual(attempts, [1, 0.95, 0.92, 0.85, 0.75, 0.58])
    attempts.removeAll()
    _ = VisionJPEG.fit(qualityPercent: 67) { quality in
      attempts.append(quality)
      return oversized
    }
    XCTAssertEqual(attempts, [0.67, 0.58])
    XCTAssertThrowsError(try failure.get()) { XCTAssertEqual($0 as? VisionJPEG.Failure, .oversize) }
    var cache = VisionFrameCache()
    XCTAssertTrue(cache.submit(withinBudget))
    XCTAssertFalse(cache.submit(oversized))
    XCTAssertEqual(cache.freshJPEG(), withinBudget)
  }

  func testVideoPreferencesPersistAndValidateSupportedRatesAndQuality() throws {
    let suite = "iris-test-\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertEqual(VisionPreferences.glassesFrameRate(defaults: defaults), 2)
    XCTAssertEqual(VisionPreferences.qualityPercent(defaults: defaults), 100)
    for rate in [2, 7, 15, 24, 30] {
      defaults.set(rate, forKey: VisionPreferences.rateKey)
      XCTAssertEqual(VisionPreferences.glassesFrameRate(defaults: defaults), rate)
    }
    defaults.set(3, forKey: VisionPreferences.rateKey)
    XCTAssertEqual(VisionPreferences.glassesFrameRate(defaults: defaults), 2)
    defaults.set(101, forKey: VisionPreferences.qualityKey)
    XCTAssertEqual(VisionPreferences.qualityPercent(defaults: defaults), 100)
    let source = try XCTUnwrap(UIImage(contentsOfFile: targetURL().path))
    for percent in [1, 58, 82, 95, 100] {
      defaults.set(percent, forKey: VisionPreferences.qualityKey)
      let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
      let quality = VisionPreferences.qualityPercent(defaults: reopened)
      XCTAssertEqual(quality, percent)
      let jpeg = try XCTUnwrap(VisionJPEG.encode(
        source, source: .glassesForeground, session: nil, qualityPercent: quality))
      XCTAssertEqual(jpeg, source.jpegData(compressionQuality: CGFloat(percent) / 100))
    }
  }

  func testBothGlassesPreviewSizesDisplayEdgesAndCorners() throws {
    let frame = try markedFrame()
    let context = CIContext(options: [.useSoftwareRenderer: true])
    let source = try XCTUnwrap(VisionFrameImage.renderGlasses(frame, in: context))
    for expanded in [false, true] {
      let width = expanded ? 192 : 88
      let height = expanded ? 256 : 66
      let view = VideoFrameView(
        source: .glasses, camera: nil, glassesImage: UIImage(cgImage: source),
        isLive: true, isExpanded: expanded
      ).frame(width: CGFloat(width), height: CGFloat(height))
      let preview = try XCTUnwrap(ImageRenderer(content: view).cgImage)
      let left = expanded ? 1 : 21
      let right = width - left - 1
      for (index, point) in [(left, 1), (right, 1), (left, height - 2), (right, height - 2)].enumerated() {
        XCTAssertEqual(dominantColor(in: preview, x: point.0, y: point.1), index)
      }
      if !expanded {
        XCTAssertEqual(dominantColor(in: preview, x: 5, y: 20),
          dominantColor(in: preview, x: 82, y: 45))
      }
    }
  }

  private func targetURL() throws -> URL {
    try XCTUnwrap(Bundle(for: Self.self).url(forResource: "iris-q1-target", withExtension: "png"))
  }

  func testJPEGQualitySweepOnQ1Target() throws {
    let url = try targetURL()
    let source = try XCTUnwrap(UIImage(contentsOfFile: url.path))
    let expected = ["Gate R7 北门十七", "Room B4 蓝色路线", "Desk K2 三号窗口", "Exit M9 请向左走"]
    let rows = [79.0, 99, 119, 139]
    for quality: CGFloat in [0.58, 0.75, 0.85, 0.92, 0.95, 1.0] {
      _ = source.jpegData(compressionQuality: quality)
      let start = ContinuousClock.now
      var data: Data?
      for _ in 0..<10 { data = source.jpegData(compressionQuality: quality) }
      let elapsed = VisionDiagnostics.milliseconds(start.duration(to: .now))
      let jpeg = try XCTUnwrap(data)
      let image = try XCTUnwrap(UIImage(data: jpeg)?.cgImage)
      XCTAssertEqual(image.width, source.cgImage?.width)
      XCTAssertEqual(image.height, source.cgImage?.height)
      let recognized = try rows.map { baseline in
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.regionOfInterest = CGRect(
          x: 0.1, y: 1 - (baseline + 2) / 215.9, width: 0.44, height: 13 / 215.9)
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first?.topCandidates(1).first?.string ?? ""
      }
      let errors = zip(expected, recognized).reduce(0) { $0 + editDistance($1.0, $1.1) }
      let count = expected.reduce(0) { $0 + normalized($1).count }
      print("Q1 JPEG quality=\(quality) bytes=\(jpeg.count) meanMs=\(Double(elapsed) / 10) CER=\(errors)/\(count) text=\(recognized)")
    }
  }

  private func normalized(_ text: String) -> [Character] {
    Array(text.precomposedStringWithCanonicalMapping.filter { !$0.isWhitespace })
  }

  private func editDistance(_ expected: String, _ read: String) -> Int {
    let target = normalized(read)
    var row = Array(0...target.count)
    for (index, character) in normalized(expected).enumerated() {
      var next = [index + 1]
      for (offset, candidate) in target.enumerated() {
        next.append(min(row[offset + 1] + 1, next[offset] + 1, row[offset] + (character == candidate ? 0 : 1)))
      }
      row = next
    }
    return row.last ?? 0
  }

  private func deliver(_ pixel: CVPixelBuffer, to pipeline: GlassesFramePipeline, pts: Int64) async throws
    -> (preview: UIImage?, jpeg: Data?, date: Date)
  {
    var format: CMVideoFormatDescription?
    XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(
      allocator: nil, imageBuffer: pixel, formatDescriptionOut: &format), noErr)
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 2),
      presentationTimeStamp: CMTime(value: pts, timescale: 2), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel,
      formatDescription: try XCTUnwrap(format), sampleTiming: &timing, sampleBufferOut: &sample), noErr)
    let ready = expectation(description: "Frame delivered")
    var delivered: (UIImage?, Data?, Date)?
    pipeline.submit(try XCTUnwrap(sample)) { preview, data, date, _ in
      delivered = (preview, data, date)
      ready.fulfill()
    }
    await fulfillment(of: [ready], timeout: 3)
    return try XCTUnwrap(delivered)
  }

  private func markedFrame() throws -> CVPixelBuffer {
    var pixel: CVPixelBuffer?
    XCTAssertEqual(CVPixelBufferCreate(nil, 96, 128, kCVPixelFormatType_32BGRA, nil, &pixel), noErr)
    let output = try XCTUnwrap(pixel)
    CVPixelBufferLockBaseAddress(output, [])
    defer { CVPixelBufferUnlockBaseAddress(output, []) }
    let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(output)).assumingMemoryBound(to: UInt32.self)
    let stride = CVPixelBufferGetBytesPerRow(output) / 4
    let colors: [UInt32] = [0xFF_FF_00_00, 0xFF_00_FF_00, 0xFF_00_00_FF, 0xFF_FF_FF_00]
    for y in 0..<128 {
      for x in 0..<96 { base[y * stride + x] = colors[(y < 64 ? 0 : 2) + (x < 48 ? 0 : 1)] }
    }
    return output
  }

  private func dominantColor(in image: CGImage, x: Int, y: Int) -> Int? {
    guard let cropped = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
    var rgb = [UInt8](repeating: 0, count: 4)
    return rgb.withUnsafeMutableBytes { buffer in
      guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
        bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
      context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      let channels = buffer.bindMemory(to: UInt8.self)
      if channels[0] > 180 && channels[1] > 180 { return 3 }
      return (0..<3).max { channels[$0] < channels[$1] }
    }
  }
}
