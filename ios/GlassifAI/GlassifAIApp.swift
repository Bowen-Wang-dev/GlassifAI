// Copyright (c) Meta Platforms, Inc. and affiliates.
// All rights reserved.
//
// This source code is licensed under the license found in the
// LICENSE file in the root directory of this source tree.
//
// GlassifAIApp.swift
//
// GlassifAI opens with a voice-first assistant experience. Meta glasses are an
// optional visual source selected in Settings, and their connection flow only
// appears when needed.
//

import Foundation
import MWDATCore
import SwiftUI

@main
struct GlassifAIApp: App {
  /// nil when the Wearables SDK could not start (no hardware, e.g. the
  /// simulator). Accessing `Wearables.shared` after a failed `configure()`
  /// traps, so nothing glasses-related may be built in that case. The camera
  /// experience does not depend on it.
  private let wearables: WearablesInterface?

  init() {
    var available: WearablesInterface?
    do {
      try Wearables.configure()
      available = Wearables.shared
    } catch {
      NSLog("[GlassifAI] Wearables SDK unavailable: \(error)")
    }
    self.wearables = available
  }

  var body: some Scene {
    WindowGroup {
      VisionRootView(wearables: wearables)
    }
  }
}

private enum GlassifAIPreviewMode {
  static var showsOnboarding: Bool {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("--preview-onboarding")
    #else
      false
    #endif
  }
}

/// Authentication and all AI traffic are device-local; Meta remains only the
/// optional glasses hardware bridge.
struct VisionRootView: View {
  let wearables: WearablesInterface?
  @State private var auth = ChatGPTAuthSession.shared

  var body: some View {
    Group {
      if GlassifAIPreviewMode.showsOnboarding || !auth.isAuthenticated {
        AccessCodeView()
      } else if let wearables {
        GlassesCapableRootView(wearables: wearables)
      } else {
        StreamSessionView(wearables: nil, wearablesVM: nil)
      }
    }
    .task {
      if case .loading = auth.status { await auth.restore() }
    }
  }
}

struct AccessCodeView: View {
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 32) {
          GlassifAIMark(size: 96)
          VStack(alignment: .leading, spacing: 12) {
            Text("Your voice. Your view.")
              .font(.largeTitle.bold())
              .accessibilityAddTraits(.isHeader)
            Text("Talk with ChatGPT about the world around you, using your iPhone or Meta glasses.")
              .foregroundStyle(.secondary)
          }
          VStack(alignment: .leading, spacing: 20) {
            Label("Ask questions aloud", systemImage: "waveform")
            Label("Get help with what you see", systemImage: "viewfinder")
            Label("Use your existing ChatGPT plan", systemImage: "person.crop.circle")
          }
          ChatGPTLoginView()
          Label("Credentials stay on this iPhone", systemImage: "lock")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(24)
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("GlassifAI")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

private struct ChatGPTLoginView: View {
  @Environment(\.openURL) private var openURL
  @State private var auth = ChatGPTAuthSession.shared
  @State private var showConsent = false

  var body: some View {
    ChatGPTAccountContent(
      status: GlassifAIPreviewMode.showsOnboarding ? .unauthenticated : auth.status,
      models: auth.availableModels,
      onConnect: { showConsent = true },
      onOpenVerification: { openURL($0) },
      onDisconnect: { Task { await auth.logout() } }
    )
    .sheet(isPresented: $showConsent) {
      ChatGPTConsentView {
        showConsent = false
        Task {
          if let login = try? await auth.startLogin() { openURL(login.verificationUrl) }
        }
      }
    }
  }
}

/// The full app when the glasses SDK is available. Registration callbacks are
/// handled alongside the same voice-first experience used in iPhone mode.
private struct GlassesCapableRootView: View {
  let wearables: WearablesInterface
  @StateObject private var viewModel: WearablesViewModel

  init(wearables: WearablesInterface) {
    self.wearables = wearables
    self._viewModel = StateObject(wrappedValue: WearablesViewModel(wearables: wearables))
  }

  var body: some View {
    StreamSessionView(wearables: wearables, wearablesVM: viewModel)
      .alert("Glasses unavailable", isPresented: $viewModel.showError) {
        Button("OK") { viewModel.dismissError() }
      } message: {
        Text(viewModel.errorMessage)
      }

    RegistrationView(viewModel: viewModel)
  }
}
