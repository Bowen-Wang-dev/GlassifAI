import SwiftUI
import UIKit

/// A passive surface for the existing capture session or received DAT frame.
/// Presentation and dismissal never start, stop, or reconfigure capture.
struct VideoFrameView: View {
  let source: CaptureSource
  let camera: GlassifAICamera?
  let glassesImage: UIImage?
  let isLive: Bool
  var isExpanded = false

  var body: some View {
    GeometryReader { geometry in
      Group {
        if isLive, source == .iPhoneCamera, let camera {
          if isExpanded {
            ExpandedCameraPreview(feed: camera.expandedPreview)
          } else {
            GlassifAICameraPreview(session: camera.captureSession)
          }
        } else if isLive, let glassesImage {
          Image(uiImage: glassesImage).resizable().scaledToFill()
        } else {
          Color(uiColor: .secondarySystemBackground)
            .overlay {
              Image(systemName: "video.slash")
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
  let camera: GlassifAICamera?
  let glassesImage: UIImage?
  let isLive: Bool
  let status: String
  let detail: String?
  let needsSystemSettings: Bool
  let onClose: () -> Void
  @AccessibilityFocusState private var closeFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Text("Video preview")
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        Button(action: onClose) {
          Text("Done")
            .font(.headline)
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityFocused($closeFocused)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 4)

      Divider()

      GeometryReader { geometry in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            let previewHeight = min((geometry.size.width - 32) / 0.75, max(80, geometry.size.height - 104))
            VideoFrameView(
              source: source, camera: camera, glassesImage: glassesImage,
              isLive: isLive, isExpanded: true
            )
            .frame(width: max(1, previewHeight * 0.75), height: max(1, previewHeight))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(source.label) camera preview. \(status)")
            .accessibilityAddTraits(.isImage)
            Label(status, systemImage: isLive ? "video.fill" : "video.slash")
              .font(.headline)
            if let detail { Text(detail).foregroundStyle(.secondary) }
            if needsSystemSettings { OpenSystemSettingsButton() }
            Text("Visual questions use the selected camera source.")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          .padding(16)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 24))
    .clipShape(RoundedRectangle(cornerRadius: 24))
    .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    .accessibilityAddTraits(.isModal)
    .accessibilityAction(.escape, onClose)
    .onAppear { closeFocused = true }
  }
}

#if DEBUG
  #Preview("Video unavailable · Light") {
    VideoPreviewView(
      source: .glasses, camera: nil, glassesImage: nil, isLive: false,
      status: "Waiting for glasses", detail: "Open your glasses and keep them near your iPhone.",
      needsSystemSettings: false, onClose: {})
  }
  #Preview("Camera permission · Dark") {
    VideoPreviewView(
      source: .iPhoneCamera, camera: nil, glassesImage: nil, isLive: false,
      status: "Camera access needed",
      detail: "Allow Camera access for Iris in iPhone Settings.",
      needsSystemSettings: true, onClose: {}
    ).preferredColorScheme(.dark)
  }
#endif
