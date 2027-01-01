import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var chatGPT = ChatGPTAuthSession.shared
  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.iPhoneCamera
    .rawValue

  @AppStorage(VisionPreferences.rateKey) private var glassesRate = VisionPreferences.defaultRate
  @AppStorage(VisionPreferences.qualityKey) private var qualityPercent = VisionPreferences.defaultQuality

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Camera source", selection: $captureSourceRaw) {
            ForEach(CaptureSource.allCases, id: \.rawValue) { source in
              Label {
                Text(source.label)
              } icon: {
                source == .glasses ? Image(.irisGlasses) : Image(systemName: "iphone")
              }
              .tag(source.rawValue)
            }
          }
          .pickerStyle(.inline)
        } header: {
          Text("Vision")
        } footer: {
          Text(
            captureSourceRaw == CaptureSource.glasses.rawValue
              ? "Uses the camera in your Meta glasses. If registration is needed, setup opens when you return. Changing source turns off the current camera."
              : "Uses this iPhone’s back camera. Changing source turns off the current camera."
          )
        }

        Section {
          Picker("Glasses frame rate", selection: $glassesRate) {
            ForEach(VisionPreferences.rates, id: \.self) { rate in
              Text("\(rate) FPS").tag(rate)
            }
          }
          VStack(alignment: .leading) {
            LabeledContent("Image quality") {
              Text("\(qualityPercent)%").monospacedDigit()
            }
            Slider(value: Binding(
              get: { Double(qualityPercent) },
              set: { qualityPercent = Int($0.rounded()) }
            ), in: 1...100, step: 1) {
              Text("Image quality")
            }
            .accessibilityValue("\(qualityPercent)%")
          }
        } header: {
          Text("Video")
        } footer: {
          Text("Frame rate applies the next time you turn on the glasses camera. Image quality applies to the next image from either camera. 100% uses maximum JPEG quality. Large images may use a lower quality to fit.")
        }

        Section {
          NavigationLink {
            ChatGPTAccountView()
          } label: {
            Label {
              Text("ChatGPT account")
            } icon: {
              ChatGPTGlyph()
            }
          }
          LabeledContent(
            "Account status", value: chatGPT.isAuthenticated ? "Connected" : "Not connected")
        } header: {
          Text("ChatGPT")
        } footer: {
          Text("Manage your connection and the account used for voice and visual questions.")
        }

        Section {
          OpenSystemSettingsButton()
        } header: {
          Text("Permissions")
        } footer: {
          Text(
            "Review camera, microphone, Bluetooth and local network access in iPhone Settings. Glasses camera permission is managed in Meta AI."
          )
        }

        Section {
          Label("On-device Codex bridge", systemImage: "iphone")
          Label("Live ChatGPT voice", systemImage: "waveform")
          Label("Memory-only camera frames", systemImage: "lock.shield")
          if let model = chatGPT.availableModels.first {
            LabeledContent("Available vision model", value: model)
          }
        } header: {
          Text("About Iris")
        } footer: {
          Text(
            "Voice and vision run directly between this iPhone and ChatGPT. No Mac, gateway, or API key."
          )
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
    .tint(GlassifAITheme.accent)
  }
}

#if DEBUG
  #Preview("Settings · Light") { SettingsView().preferredColorScheme(.light) }
  #Preview("Settings · Dark · Large text") {
    SettingsView().preferredColorScheme(.dark).dynamicTypeSize(.accessibility2)
  }
#endif
