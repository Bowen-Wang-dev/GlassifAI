import SwiftUI
import UIKit

enum GlassifAITheme {
  static let accent = Color.accentColor
}

struct GlassifAIMark: View {
  let size: CGFloat

  var body: some View {
    Image(.irisGlasses)
      .resizable()
      .scaledToFit()
      .foregroundStyle(.tint)
      .frame(width: size, height: size * 0.36)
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

struct ChatGPTGlyph: View {
  @ScaledMetric(relativeTo: .body) private var size = 19.0

  var body: some View {
    Image(.irisRobot)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

struct SessionStatusRow<Icon: View>: View {
  let title: String
  let value: String
  let icon: Icon
  @Environment(\.dynamicTypeSize) private var typeSize

  init(title: String, value: String, symbol: String) where Icon == Image {
    self.init(title: title, value: value) { Image(systemName: symbol) }
  }

  init(title: String, value: String, @ViewBuilder icon: () -> Icon) {
    self.title = title
    self.value = value
    self.icon = icon()
  }

  private var label: some View {
    Label {
      Text(title)
    } icon: {
      icon
    }
  }

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 4) {
          label
          Text(value).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        LabeledContent {
          Text(value)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
        } label: {
          label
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
