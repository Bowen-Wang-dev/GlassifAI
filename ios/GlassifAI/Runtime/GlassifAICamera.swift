import AVFoundation
import CoreImage
import SwiftUI
import UIKit

@MainActor
final class GlassifAICamera: NSObject, ObservableObject {
  @Published private(set) var isRunning = false
  @Published private(set) var errorMessage: String?

  private let captureSession: AVCaptureSession
  let previewSurface: GlassifAICameraPreview.Surface
  var onVisionJPEG: ((Data) -> Void)?

  private let sessionQueue = DispatchQueue(label: "ai.glassifai.camera.session")
  private let outputQueue = DispatchQueue(label: "ai.glassifai.camera.frames")
  private let ciContext = CIContext()
  private var configured = false
  private var lastVisionFrame = Date.distantPast

  override init() {
    let session = AVCaptureSession()
    captureSession = session
    previewSurface = GlassifAICameraPreview.Surface(session: session)
    super.init()
  }

  func start() async {
    let authorized = await requestPermission()
    guard authorized else {
      errorMessage = "Camera access is required to let GlassifAI see with your iPhone."
      return
    }
    do {
      try await configureIfNeeded()
      await withCheckedContinuation { continuation in
        sessionQueue.async { [captureSession] in
          if !captureSession.isRunning { captureSession.startRunning() }
          continuation.resume()
        }
      }
      isRunning = true
      errorMessage = nil
    } catch {
      errorMessage = "The iPhone camera could not start."
    }
  }

  func stop() async {
    await withCheckedContinuation { continuation in
      sessionQueue.async { [captureSession] in
        if captureSession.isRunning { captureSession.stopRunning() }
        continuation.resume()
      }
    }
    isRunning = false
  }

  private func requestPermission() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
    default: return false
    }
  }

  private func configureIfNeeded() async throws {
    guard !configured else { return }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      sessionQueue.async { [weak self] in
        guard let self else {
          continuation.resume(throwing: CameraError.unavailable)
          return
        }
        do {
          self.captureSession.beginConfiguration()
          defer { self.captureSession.commitConfiguration() }
          self.captureSession.sessionPreset = .high
          guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.unavailable
          }
          let input = try AVCaptureDeviceInput(device: device)
          guard self.captureSession.canAddInput(input) else { throw CameraError.unavailable }
          self.captureSession.addInput(input)

          let output = AVCaptureVideoDataOutput()
          output.alwaysDiscardsLateVideoFrames = true
          output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
          ]
          output.setSampleBufferDelegate(self, queue: self.outputQueue)
          guard self.captureSession.canAddOutput(output) else { throw CameraError.unavailable }
          self.captureSession.addOutput(output)
          if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
          }
          self.configured = true
          continuation.resume()
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }
}

extension GlassifAICamera: AVCaptureVideoDataOutputSampleBufferDelegate {
  nonisolated func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    Task { @MainActor [weak self] in
      guard let self, Date().timeIntervalSince(self.lastVisionFrame) >= 1 else { return }
      self.lastVisionFrame = Date()
      let image = CIImage(cvPixelBuffer: pixelBuffer)
      guard let cgImage = self.ciContext.createCGImage(image, from: image.extent),
            let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.58) else { return }
      self.onVisionJPEG?(jpeg)
    }
  }
}

struct GlassifAICameraPreview: UIViewRepresentable {
  let surface: Surface
  let isExpanded: Bool

  func makeUIView(context: Context) -> PreviewView {
    PreviewView(isExpanded: isExpanded)
  }

  func updateUIView(_ uiView: PreviewView, context: Context) {
    uiView.setSurface(surface)
  }

  static func dismantleUIView(_ uiView: PreviewView, coordinator: ()) {
    uiView.setSurface(nil)
  }

  @MainActor
  final class Surface {
    let previewLayer: AVCaptureVideoPreviewLayer
    private weak var thumbnail: PreviewView?
    private weak var expanded: PreviewView?

    init(session: AVCaptureSession) {
      previewLayer = AVCaptureVideoPreviewLayer(session: session)
      previewLayer.videoGravity = .resizeAspectFill
    }

    func updateHost(_ view: PreviewView, isVisible: Bool) {
      if view.isExpanded {
        if isVisible {
          expanded = view
        } else if expanded === view {
          expanded = nil
        }
      } else {
        if isVisible {
          thumbnail = view
        } else if thumbnail === view {
          thumbnail = nil
        }
      }

      // Keep one preview connection to the running capture session. Moving the
      // layer between views avoids reconfiguring it during sheet transitions.
      let target = expanded ?? thumbnail
      guard previewLayer.superlayer !== target?.layer else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      previewLayer.removeFromSuperlayer()
      if let target {
        previewLayer.frame = target.bounds
        target.layer.addSublayer(previewLayer)
      }
      CATransaction.commit()
    }
  }

  final class PreviewView: UIView {
    let isExpanded: Bool
    private var surface: Surface?

    init(isExpanded: Bool) {
      self.isExpanded = isExpanded
      super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(isExpanded:)") }

    func setSurface(_ surface: Surface?) {
      guard self.surface !== surface else { return }
      self.surface?.updateHost(self, isVisible: false)
      self.surface = surface
      surface?.updateHost(self, isVisible: window != nil)
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      surface?.updateHost(self, isVisible: window != nil)
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let previewLayer = surface?.previewLayer, previewLayer.superlayer === layer else {
        return
      }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      previewLayer.frame = bounds
      CATransaction.commit()
    }
  }
}

private enum CameraError: Error {
  case unavailable
}
