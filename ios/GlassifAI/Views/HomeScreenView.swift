import MWDATCore
import SwiftUI

struct HomeScreenView: View {
  @ObservedObject var viewModel: WearablesViewModel
  let onRegistered: () -> Void
  @State private var showSettings = false
  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.glasses
    .rawValue

  var body: some View {
    NavigationStack {
      GlassesSetupContent(
        isRegistering: viewModel.registrationState == .registering,
        onConnect: { viewModel.connectGlasses() },
        onUsePhone: { captureSourceRaw = CaptureSource.iPhoneCamera.rawValue }
      )
      .navigationTitle("Connect glasses")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Settings", systemImage: "gearshape") { showSettings = true }
            .frame(minWidth: 44, minHeight: 44)
        }
      }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .onChange(of: viewModel.registrationState) { _, state in
      if state == .registered { onRegistered() }
    }
    .onAppear {
      if viewModel.registrationState == .registered { onRegistered() }
    }
  }
}

struct GlassesSetupContent: View {
  let isRegistering: Bool
  let onConnect: () -> Void
  let onUsePhone: () -> Void

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 16) {
          GlassifAIMark(size: 80)
          Text("Talk about what you see")
            .font(.title.bold())
            .accessibilityAddTraits(.isHeader)
          Text(
            "Connect your Meta glasses for first-person visual questions and voice conversations."
          )
          .foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
      }
      Section("Before connecting") {
        Label("Pair your glasses in the Meta AI app", systemImage: "eyeglasses")
        Label("Keep your glasses open and near your iPhone", systemImage: "iphone")
        Label(
          "Enable Developer Mode in Meta AI for this development build",
          systemImage: "wrench.and.screwdriver")
      }
      if isRegistering {
        Section {
          ProgressView("Waiting for Meta AI…")
            .frame(minHeight: 44)
          Text(
            "Approve the connection in Meta AI, then return here. You can use the iPhone camera while glasses setup is unavailable."
          )
          .foregroundStyle(.secondary)
        }
      }
      Section {
        Text(
          "Meta AI opens to approve registration and camera access. Voice conversations start from GlassifAI after setup."
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
      }
    }
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: 12) {
        Button(action: onConnect) {
          Label(
            isRegistering ? "Connecting glasses…" : "Connect glasses", systemImage: "eyeglasses"
          )
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle(prominent: true)
        .disabled(isRegistering)
        Button(action: onUsePhone) {
          Label("Use iPhone camera", systemImage: "iphone")
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .nativeActionStyle()
      }
      .controlSize(.large)
      .frame(maxWidth: 640)
      .padding()
      .frame(maxWidth: .infinity)
      .background(Color(uiColor: .systemGroupedBackground))
    }
  }
}

#if DEBUG
  #Preview("Glasses setup · Light · Compact", traits: .fixedLayout(width: 320, height: 568)) {
    NavigationStack { GlassesSetupContent(isRegistering: false, onConnect: {}, onUsePhone: {}) }
  }
  #Preview("Glasses registering · Dark") {
    NavigationStack { GlassesSetupContent(isRegistering: true, onConnect: {}, onUsePhone: {}) }
      .preferredColorScheme(.dark).dynamicTypeSize(.accessibility2)
  }
#endif
