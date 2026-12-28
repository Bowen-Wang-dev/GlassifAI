import SwiftUI
import UIKit

enum GlassifAITheme {
  static let accent = Color.accentColor
}

struct GlassifAIMark: View {
  let size: CGFloat

  var body: some View {
    Image(systemName: "eyeglasses")
      .resizable()
      .scaledToFit()
      .foregroundStyle(.tint)
      .frame(width: size, height: size * 0.52)
      .accessibilityHidden(true)
  }
}

/// System glass is reserved for actions. Earlier systems and Reduce
/// Transparency use solid, native bordered controls instead of simulated glass.
private struct NativeActionStyle: ViewModifier {
  let prominent: Bool
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOS 26.0, *), !reduceTransparency {
      if prominent {
        content.buttonStyle(.glassProminent)
      } else {
        content.buttonStyle(.glass)
      }
    } else if prominent {
      content.buttonStyle(.borderedProminent)
    } else {
      content.buttonStyle(.bordered)
    }
  }
}

extension View {
  func nativeActionStyle(prominent: Bool = false) -> some View {
    modifier(NativeActionStyle(prominent: prominent))
  }
}

struct NativeActionGroup<Content: View>: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  @ViewBuilder var body: some View {
    if #available(iOS 26.0, *), !reduceTransparency {
      GlassEffectContainer(spacing: 12) { content }
    } else {
      content
    }
  }
}

struct SessionStatusRow: View {
  let title: String
  let value: String
  let symbol: String
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 4) {
          Label(title, systemImage: symbol)
          Text(value).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        LabeledContent {
          Text(value)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
        } label: {
          Label(title, systemImage: symbol)
        }
      }
    }
    .font(.subheadline)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}

struct OpenSystemSettingsButton: View {
  @Environment(\.openURL) private var openURL

  var body: some View {
    Button {
      if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    } label: {
      Label("Open iPhone Settings", systemImage: "arrow.up.forward.app")
        .frame(minHeight: 44)
    }
  }
}
