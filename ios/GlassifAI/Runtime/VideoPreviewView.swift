import AVFoundation
import SwiftUI
import UIKit

/// A passive surface for the existing capture session or received DAT frame.
/// Presentation and dismissal never start, stop, or reconfigure capture.
struct VideoFrameView: View {
  let source: CaptureSource
  let cameraSession: AVCaptureSession?
  let glassesImage: UIImage?
  let isLive: Bool

  var body: some View {
    GeometryReader { geometry in
      Group {
        if isLive, source == .iPhoneCamera, let cameraSession {
          GlassifAICameraPreview(session: cameraSession)
        } else if isLive, let glassesImage {
          Image(uiImage: glassesImage).resizable().scaledToFill()
        } else {
          Color(uiColor: .secondarySystemBackground)
            .overlay {
              Image(systemName: source == .glasses ? "eyeglasses" : "camera")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            }
        }
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
      .clipped()
    }
  }
}

struct VideoPreviewView: View {
  let source: CaptureSource
  let cameraSession: AVCaptureSession?
  let glassesImage: UIImage?
  let isLive: Bool
  let status: String
  let detail: String
  let needsSystemSettings: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          VideoFrameView(
            source: source, cameraSession: cameraSession, glassesImage: glassesImage, isLive: isLive
          )
          .aspectRatio(0.75, contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 16))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(source.label) camera preview. \(status)")
          .accessibilityAddTraits(.isImage)
          Label(status, systemImage: isLive ? "video.fill" : "video.slash")
            .font(.headline)
          Text(detail).foregroundStyle(.secondary)
          if needsSystemSettings { OpenSystemSettingsButton() }
          Text("Visual questions use the selected camera source.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 520)
        .padding(20)
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("Video preview")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
  }
}

#if DEBUG
  #Preview("Video unavailable · Light") {
    VideoPreviewView(
      source: .glasses, cameraSession: nil, glassesImage: nil, isLive: false,
      status: "Waiting for glasses", detail: "Open your glasses and keep them near your iPhone.",
      needsSystemSettings: false)
  }
  #Preview("Camera permission · Dark") {
    VideoPreviewView(
      source: .iPhoneCamera, cameraSession: nil, glassesImage: nil, isLive: false,
      status: "Camera access needed",
      detail: "Allow Camera access for GlassifAI in iPhone Settings.",
      needsSystemSettings: true
    ).preferredColorScheme(.dark)
  }
#endif
