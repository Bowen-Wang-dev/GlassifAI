# Iris

<img src="ios/GlassifAI/Assets.xcassets/AppIcon.appiconset/Iris-AppIcon.png" alt="Iris app icon" width="96" />

<p align="center">
  <a href="https://github.com/iannellomarco/GlassifAI/stargazers"><img src="https://img.shields.io/github/stars/iannellomarco/GlassifAI?style=for-the-badge&color=7c5cff" alt="GlassifAI upstream GitHub stars" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-61efff?style=for-the-badge" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/iOS-17.2%2B-111827?style=for-the-badge&logo=apple" alt="iOS 17.2 or newer" />
  <img src="https://img.shields.io/badge/API_key-not_required-0f766e?style=for-the-badge" alt="No API key required" />
</p>

<p align="center"><strong>Live ChatGPT voice and visual understanding for iPhone and Meta glasses.</strong></p>

Iris is a fork of [GlassifAI](https://github.com/iannellomarco/GlassifAI). It uses your iPhone camera or compatible Meta glasses, listens through a native low-latency voice session, and answers using your existing ChatGPT plan. The complete runtime lives on the iPhone: no Mac companion, hosted gateway, shared account, or OpenAI API key.

<p align="center">
  <img src="assets/screenshots/onboarding.jpg" alt="Legacy GlassifAI screenshot of ChatGPT privacy and onboarding" width="300" />
  <img src="assets/screenshots/camera.jpg" alt="Legacy GlassifAI screenshot of the camera and voice interface" width="300" />
</p>

> **Artwork note**
> Iris uses its own app icon and custom glasses and robot icons. The screenshots above and the [social image](assets/glassifai-social.png) are from the original GlassifAI project and are kept here for reference.

## Why it is different

- **Talk naturally** — native, interruptible WebRTC voice with spoken responses.
- **Stay hands-free once connected** — glasses HFP audio carries the mic and speaker. Supported gestures can mute or unmute the microphone during a call.
- **Ask about the world** — “What am I looking at?”, signs, screens, objects, colors, and documents.
- **Use the camera you want** — switch between the iPhone and connected Meta glasses.
- **One clean login** — OpenAI’s device-code flow; no embedded web-session workaround.
- **Private by design** — credentials use `ThisDeviceOnly` Keychain protection and camera frames stay memory-only.
- **Actually iPhone-only** — a pinned Codex Rust client is compiled into the app as an XCFramework.

## Architecture

```text
┌────────────────────────────── iPhone ──────────────────────────────┐
│                                                                    │
│  iPhone camera ─┐                     ┌─ ChatGPT live voice         │
│                  ├─ Iris ─ WebRTC ┤                            │
│  Meta glasses ──┘       │             └─ authenticated sideband    │
│                          │                         │                 │
│                          └─ memory-only JPEG ─ Codex Responses      │
│                                                                    │
│  Keychain: device OAuth + refresh token                            │
└────────────────────────────────────────────────────────────────────┘
```

The embedded bridge uses pinned OpenAI Codex `0.149` realtime primitives. Swift owns camera capture, WebRTC media, interface state, and visual analysis; Rust owns authenticated call creation and the realtime sideband protocol.

## Documentation

- [Iris development roadmap](docs/IRIS_DEVELOPMENT_ROADMAP.md) — current baseline, research, planned work, and device test matrix.
- [Architecture](docs/ARCHITECTURE.md) — components, data flow, concurrency, voice, and visual delegation.
- [Building](docs/BUILDING.md) — native bridge reproduction, Xcode signing, installation, screenshots, and troubleshooting.
- [Login with ChatGPT](docs/AUTHENTICATION.md) — device authorization, refresh, Keychain storage, and model discovery.
- [Security and privacy model](docs/SECURITY-MODEL.md) — trust boundaries, data inventory, logging rules, and repository hygiene.
- [Porting Codex to iOS](docs/CODEX-IOS-PORT.md) — the complete technical story behind the embedded Rust realtime bridge.

## Requirements

- iPhone running iOS 17.2 or newer
- Xcode 27 beta for the verified development setup
- Rust stable with iOS targets (only when rebuilding the embedded bridge)
- ChatGPT account with eligible Codex and voice access
- Meta glasses are optional; iPhone camera mode supports the full voice-and-vision flow

## Build

```bash
git clone https://github.com/Bowen-Wang-dev/GlassifAI.git
cd GlassifAI

# Build the embedded Codex XCFramework. This is generated and not committed.
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  ./scripts/build-native.sh

# Build the signed iPhone app.
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -project ios/Iris.xcodeproj \
  -scheme Iris \
  -destination generic/platform=iOS \
  -configuration Debug \
  -allowProvisioningUpdates build
```

Open `ios/Iris.xcodeproj` to select your signing team and run from Xcode. The bundle identifier is `com.marcoiannello.GlassifAI`; change it if your signing account requires a unique identifier.

## First run

1. Tap **Continue with ChatGPT**.
2. Complete OpenAI’s device-code verification in the browser.
3. Choose **iPhone** or **Glasses** as the vision source.
4. Tap **Start conversation**. With **Glasses** selected, Iris prefers their Bluetooth HFP microphone and speaker.
5. Turn on the camera when you want to ask about what you see. The camera starts off and can be turned off while the call continues.
6. Ask “What am I looking at?” or “Cosa sto guardando?”

For Meta glasses, enable Developer Mode in Meta AI and ensure the Wearables Developer Center callback scheme matches `glassifai://`. DAT exposes session-state changes rather than raw gesture events, so long-press, doff, fold, and link loss cannot be distinguished. Cold-starting a call from the glasses is not supported; the temple controls become active after the call starts.

## Repository layout

```text
ios/       SwiftUI app, Meta DAT integration, and generated framework location
native/    Minimal Rust-to-C bridge compiled for iOS
vendor/    Pinned, patched Codex source required to reproduce the bridge
scripts/   Reproducible native build tooling
assets/    Legacy GlassifAI screenshots and repository artwork
```

The repository intentionally excludes the original VisionClaw gateway, Android experiment, Gemini/OpenClaw paths, hosted agents, deployment manifests, and generated build caches.

## Security

- OAuth credentials are stored with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
- Tokens and camera images are never written to Iris logs.
- Visual frames are bounded JPEGs held in memory and sent only for visual questions.
- Disconnecting removes the local ChatGPT session.
- There is no TLS bypass, credential pooling, analytics SDK, or Iris-controlled backend.

## Important compatibility note

ChatGPT’s subscription-backed realtime transport is private and unsupported. It may change without notice. Iris pins the Codex implementation used by the app so protocol behavior is auditable and reproducible, but upstream entitlement or protocol changes can still require an update.

## License

Original GlassifAI code and branding are available under the [MIT License](LICENSE), copyright © 2026 Marco Iannello. Meta sample code, OpenAI Codex, LiveKit WebRTC, and other dependencies retain their respective terms; see [Third-party notices](THIRD_PARTY_NOTICES.md).

<p align="center">Original GlassifAI project by <a href="https://github.com/iannellomarco">Marco Iannello</a>.</p>
