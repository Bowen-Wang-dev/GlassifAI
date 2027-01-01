import CoreImage
import CoreMedia
import UIKit

enum VisionPreferences {
  static let rateKey = "IrisGlassesFrameRate"
  static let qualityKey = "IrisJPEGQualityPercent"
  static let rates = [2, 7, 15, 24, 30]
  static let defaultRate = 2
  static let defaultQuality = 100

  static func glassesFrameRate(defaults: UserDefaults = .standard) -> Int {
    let rate = defaults.integer(forKey: rateKey)
    return rates.contains(rate) ? rate : defaultRate
  }

  static func qualityPercent(defaults: UserDefaults = .standard) -> Int {
    let percent = defaults.integer(forKey: qualityKey)
    return (1...100).contains(percent) ? percent : defaultQuality
  }
}

enum VisionFrameImage {
  // DAT has already decoded the stream to visible pixels. Keep the entire
  // buffer for both preview and upload, even with a smaller presentation aperture.
  static func renderGlasses(_ pixel: CVPixelBuffer, in context: CIContext) -> CGImage? {
    let image = CIImage(cvPixelBuffer: pixel)
    return context.createCGImage(image, from: image.extent)
  }

  static func renderPhone(
    _ pixel: CVPixelBuffer, format: CMFormatDescription?, in context: CIContext
  ) -> CGImage? {
    let image = CIImage(cvPixelBuffer: pixel)
    var aperture = CVImageBufferGetCleanRect(pixel)
    if CVBufferCopyAttachment(pixel, kCVImageBufferCleanApertureKey, nil) == nil, let format {
      let dimensions = CMVideoFormatDescriptionGetDimensions(format)
      if dimensions.width == CVPixelBufferGetWidth(pixel),
        dimensions.height == CVPixelBufferGetHeight(pixel)
      {
        aperture = CMVideoFormatDescriptionGetCleanAperture(format, originIsAtTopLeft: false)
      }
    }
    // Use Core Image's lower-left coordinates. Round outward to retain edge pixels.
    let bounds = image.extent.intersection(aperture.integral)
    return context.createCGImage(image, from: bounds.isEmpty ? image.extent : bounds)
  }
}

enum VisionJPEG {
  static let byteBudget = 2_500_000
  private static let fallbackPercents = [95, 92, 85, 75, 58]

  struct Encoded {
    let data: Data
    let quality: CGFloat
  }

  enum Failure: Error {
    case encoding, oversize
  }

  static func encode(
    _ image: UIImage, source: VisionDiagnostics.Source, session: UUID?,
    qualityPercent: Int = VisionPreferences.qualityPercent()
  ) -> Data? {
    let start = ContinuousClock.now
    switch fit(qualityPercent: qualityPercent, encode: { image.jpegData(compressionQuality: $0) }) {
    case .success(let jpeg):
      VisionDiagnostics.record(.jpegEncoded, in: source, session: session, sample: .init(
        bytes: jpeg.data.count, durationMilliseconds: VisionDiagnostics.milliseconds(start.duration(to: .now)),
        jpegQuality: Double(jpeg.quality)))
      return jpeg.data
    case .failure(let error):
      VisionDiagnostics.record(error == .oversize ? .jpegOversize : .jpegFailed,
        in: source, session: session)
      return nil
    }
  }

  static func fit(
    qualityPercent: Int, encode: (CGFloat) -> Data?
  ) -> Result<Encoded, Failure> {
    let requested = min(100, max(1, qualityPercent))
    let attempts = [requested] + fallbackPercents.filter { $0 < requested }
    for percent in attempts {
      let quality = CGFloat(percent) / 100
      guard let data = encode(quality), !data.isEmpty else { return .failure(.encoding) }
      if data.count <= byteBudget { return .success(Encoded(data: data, quality: quality)) }
    }
    return .failure(.oversize)
  }
}
