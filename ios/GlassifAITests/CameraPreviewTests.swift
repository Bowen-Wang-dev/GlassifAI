import AVFoundation
import UIKit
import XCTest

@testable import GlassifAI

@MainActor
final class CameraPreviewTests: XCTestCase {
  func testExpandedPreviewReturnsTheSameLayerToThumbnailOnDismissal() {
    let session = AVCaptureSession()
    let surface = GlassifAICameraPreview.Surface(session: session)
    let window = UIWindow()
    let thumbnail = GlassifAICameraPreview.PreviewView(isExpanded: false)
    thumbnail.frame = CGRect(x: 0, y: 0, width: 88, height: 66)
    thumbnail.setSurface(surface)
    window.addSubview(thumbnail)

    let previewLayer = surface.previewLayer
    XCTAssertTrue(previewLayer.superlayer === thumbnail.layer)
    XCTAssertEqual(previewLayer.frame, thumbnail.bounds)

    for _ in 0..<3 {
      let expanded = GlassifAICameraPreview.PreviewView(isExpanded: true)
      expanded.frame = CGRect(x: 0, y: 0, width: 320, height: 426)
      window.addSubview(expanded)
      expanded.setSurface(surface)

      XCTAssertTrue(previewLayer.superlayer === expanded.layer)
      XCTAssertEqual(previewLayer.frame, expanded.bounds)
      XCTAssertTrue(previewLayer.session === session)

      expanded.removeFromSuperview()

      XCTAssertTrue(previewLayer.superlayer === thumbnail.layer)
      XCTAssertEqual(previewLayer.frame, thumbnail.bounds)
      XCTAssertTrue(previewLayer.session === session)
    }

    thumbnail.setSurface(nil)
    XCTAssertNil(previewLayer.superlayer)
  }
}
