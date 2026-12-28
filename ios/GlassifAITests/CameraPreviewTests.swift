import AVFoundation
import UIKit
import XCTest

@testable import GlassifAI

@MainActor
final class CameraPreviewTests: XCTestCase {
  func testExpandedPreviewConsumesFramesWithoutMovingTheThumbnailLayer() throws {
    let session = AVCaptureSession()
    let feed = ExpandedCameraPreview.Feed()
    let window = UIWindow()
    let thumbnail = GlassifAICameraPreview.PreviewView()
    thumbnail.frame = CGRect(x: 0, y: 0, width: 88, height: 66)
    thumbnail.previewLayer.session = session
    window.addSubview(thumbnail)

    let previewLayer = thumbnail.previewLayer

    for _ in 0..<3 {
      let expanded = ExpandedCameraPreview.PreviewView()
      expanded.frame = CGRect(x: 0, y: 0, width: 320, height: 426)
      window.addSubview(expanded)
      expanded.setFeed(feed)

      let openFrame = try makeVideoFrame()
      feed.enqueue(openFrame)
      XCTAssertNotNil(CMSampleBufferGetSampleAttachmentsArray(openFrame, createIfNecessary: false))
      XCTAssertTrue(previewLayer === thumbnail.layer)
      XCTAssertTrue(previewLayer.superlayer === window.layer)
      XCTAssertTrue(previewLayer.session === session)

      expanded.setFeed(nil)
      expanded.removeFromSuperview()

      let closedFrame = try makeVideoFrame()
      feed.enqueue(closedFrame)
      XCTAssertNil(CMSampleBufferGetSampleAttachmentsArray(closedFrame, createIfNecessary: false))
      XCTAssertTrue(previewLayer.superlayer === window.layer)
      XCTAssertTrue(previewLayer.session === session)
    }
  }

  private func makeVideoFrame() throws -> CMSampleBuffer {
    var image: CVPixelBuffer?
    XCTAssertEqual(
      CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, nil, &image),
      kCVReturnSuccess)
    let pixelBuffer = try XCTUnwrap(image)
    var videoFormat: CMVideoFormatDescription?
    XCTAssertEqual(
      CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: nil, imageBuffer: pixelBuffer, formatDescriptionOut: &videoFormat),
      noErr)
    let format = try XCTUnwrap(videoFormat)
    var timing = CMSampleTimingInfo(
      duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
    var frame: CMSampleBuffer?
    XCTAssertEqual(
      CMSampleBufferCreateReadyWithImageBuffer(
        allocator: nil, imageBuffer: pixelBuffer, formatDescription: format,
        sampleTiming: &timing, sampleBufferOut: &frame),
      noErr)
    return try XCTUnwrap(frame)
  }
}
