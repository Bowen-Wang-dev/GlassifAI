import SwiftUI
import UIKit

/// Shared display for onboarding and account settings. Authentication remains
/// in ChatGPTAuthSession; these callbacks preserve the existing device-code flow.
struct ChatGPTAccountContent: View {
  let status: ChatGPTAuthStatus
  let models: [String]
  let onConnect: () -> Void
  let onOpenVerification: (URL) -> Void
  let onDisconnect: () -> Void
  @State private var copiedCode = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      switch status {
      case .loading:
        ProgressView("Restoring ChatGPT account…")
          .frame(maxWidth: .infinity, minHeight: 44)
      case .connecting:
        ProgressView("Connecting to OpenAI…")
          .frame(maxWidth: .infinity, minHeight: 44)
      case .pending(let login):
        Text("Finish connecting").font(.headline).accessibilityAddTraits(.isHeader)
        Text(
          "Enter this one-time code on OpenAI’s verification page. Return here after you approve access."
        )
        .foregroundStyle(.secondary)
        Text(verbatim: login.userCode)
          .font(.system(.title2, design: .monospaced).bold())
          .textSelection(.enabled)
          .accessibilityLabel("Verification code")
          .accessibilityValue(login.userCode.map(String.init).joined(separator: " "))
        Button {
          UIPasteboard.general.string = login.userCode
          copiedCode = true
        } label: {
          Label(
            copiedCode ? "Code copied" : "Copy code",
            systemImage: copiedCode ? "checkmark" : "doc.on.doc"
          )
          .frame(minHeight: 44)
        }
        Button {
          onOpenVerification(login.verificationUrl)
        } label: {
          Label("Open OpenAI", systemImage: "arrow.up.right")
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle(prominent: true)
      case .authenticated(let user):
        Label("Account connected", systemImage: "checkmark.circle")
          .font(.headline)
        if let identity = user.email ?? user.name {
          Text(identity).textSelection(.enabled)
        }
        if let plan = user.plan { LabeledContent("Plan", value: plan) }
        if !models.isEmpty { LabeledContent("Available models", value: String(models.count)) }
        Button("Disconnect ChatGPT", role: .destructive, action: onDisconnect)
          .frame(minHeight: 44)
      case .error(let message):
        Label("Couldn’t connect", systemImage: "exclamationmark.triangle")
          .font(.headline)
        Text(message).foregroundStyle(.secondary).textSelection(.enabled)
        Button("Try again", action: onConnect)
          .frame(minHeight: 44)
          .nativeActionStyle(prominent: true)
      case .unauthenticated:
        Button(action: onConnect) {
          Label {
            Text("Continue with ChatGPT")
          } icon: {
            ChatGPTGlyph()
          }
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle(prominent: true)
      }
    }
    .controlSize(.large)
    .fixedSize(horizontal: false, vertical: true)
    .onChange(of: status) { _, _ in copiedCode = false }
    .sensoryFeedback(trigger: copiedCode) { _, copied in copied ? .success : nil }
  }
}

struct ChatGPTAccountView: View {
  @State private var auth = ChatGPTAuthSession.shared
  @State private var showConsent = false
  @State private var confirmDisconnect = false
  @Environment(\.openURL) private var openURL

  var body: some View {
    Form {
      Section {
        ChatGPTAccountContent(
          status: auth.status, models: auth.availableModels,
          onConnect: { showConsent = true },
          onOpenVerification: { openURL($0) },
          onDisconnect: { confirmDisconnect = true })
      } header: {
        Text("Account")
      } footer: {
        Text("Credentials stay in this iPhone’s protected Keychain and are sent only to OpenAI.")
      }
      Section("Voice and vision") {
        Text(
          "Iris uses your ChatGPT plan for live voice and visual questions. Availability depends on your account."
        )
        .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("ChatGPT account")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showConsent) {
      ChatGPTConsentView {
        showConsent = false
        Task {
          if let login = try? await auth.startLogin() { openURL(login.verificationUrl) }
        }
      }
    }
    .confirmationDialog(
      "Disconnect ChatGPT?", isPresented: $confirmDisconnect, titleVisibility: .visible
    ) {
      Button("Disconnect ChatGPT", role: .destructive) { Task { await auth.logout() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This removes the local session from this iPhone. You can connect again at any time.")
    }
    .task {
      if case .loading = auth.status { await auth.restore() }
    }
  }
}

struct ChatGPTConsentView: View {
  let onContinue: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text("Iris uses your ChatGPT plan for live voice and visual requests.")
        }
        Section("Before you connect") {
          Label("Credentials are protected by this iPhone’s Keychain", systemImage: "key")
          Label(
            "Selected camera frames are sent to OpenAI for visual questions", systemImage: "camera")
          Label("Disconnecting removes the local session", systemImage: "trash")
        }
        Section {
          Text("Continue to OpenAI in your browser to approve access, then return to GlassifAI.")
            .foregroundStyle(.secondary)
        }
      }
      .navigationTitle("Connect ChatGPT")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", role: .cancel) { dismiss() }
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(action: onContinue) {
          Text("Continue to OpenAI").frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle(prominent: true)
        .controlSize(.large)
        .padding()
        .background(Color(uiColor: .systemGroupedBackground))
      }
    }
    .presentationDetents([.large])
  }
}

#if DEBUG
  #Preview("Account · Signed out") {
    Form {
      ChatGPTAccountContent(
        status: .unauthenticated, models: [], onConnect: {},
        onOpenVerification: { _ in }, onDisconnect: {})
    }
  }
  #Preview("Account · Error · Dark") {
    Form {
      ChatGPTAccountContent(
        status: .error(
          "OpenAI could not be reached. Check your internet connection and try again."),
        models: [], onConnect: {}, onOpenVerification: { _ in }, onDisconnect: {})
    }.preferredColorScheme(.dark)
  }
  #Preview("Account · Loading") {
    Form {
      ChatGPTAccountContent(
        status: .loading, models: [], onConnect: {},
        onOpenVerification: { _ in }, onDisconnect: {})
    }
  }
  #Preview("Consent · Accessibility") {
    ChatGPTConsentView(onContinue: {}).dynamicTypeSize(.accessibility3)
  }
#endif

#if DEBUG
  #Preview("Account · Verification · Compact", traits: .fixedLayout(width: 320, height: 568)) {
    Form {
      ChatGPTAccountContent(
        status: .pending(
          .init(
            deviceAuthId: "preview-only", userCode: "DEMO-CODE",
            verificationUrl: ChatGPTAPI.deviceVerification, interval: 5, expiresAt: 0)),
        models: [], onConnect: {}, onOpenVerification: { _ in }, onDisconnect: {})
    }
  }
  #Preview("Account · Connected") {
    Form {
      ChatGPTAccountContent(
        status: .authenticated(
          .init(
            accountId: "preview-only", email: nil,
            name: "Preview account", plan: nil)),
        models: [], onConnect: {}, onOpenVerification: { _ in }, onDisconnect: {})
    }
  }
#endif
