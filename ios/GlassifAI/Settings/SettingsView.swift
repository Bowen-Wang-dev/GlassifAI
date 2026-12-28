import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var chatGPT = ChatGPTAuthSession.shared
  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.iPhoneCamera
    .rawValue

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Camera source", selection: $captureSourceRaw) {
            ForEach(CaptureSource.allCases, id: \.rawValue) { source in
              Label(source.label, systemImage: source == .glasses ? "eyeglasses" : "iphone")
                .tag(source.rawValue)
            }
          }
          .pickerStyle(.inline)
        } header: {
          Text("Vision")
        } footer: {
          Text(
            captureSourceRaw == CaptureSource.glasses.rawValue
              ? "Uses the camera in your Meta glasses. If registration is needed, setup opens when you return. Changing source ends the current voice conversation."
              : "Uses this iPhone’s back camera. Changing source ends the current voice conversation."
          )
        }

        Section {
          NavigationLink {
            ChatGPTAccountView()
          } label: {
            Label("ChatGPT account", systemImage: "person.crop.circle")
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
          Text("About GlassifAI")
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
