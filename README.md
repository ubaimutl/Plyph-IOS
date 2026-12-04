<p align="center">
  <img src="docs/images/plyph-logo.svg" width="128" height="128" alt="Plyph logo">
</p>

<h1 align="center">Plyph for iOS</h1>

<p align="center">
  AI text actions from a native iOS 26 Liquid Glass app and custom keyboard.
  <br>
  Correct, rewrite, ask questions, refine results, or run custom prompts using the provider you choose.
</p>

<p align="center">
  <img alt="iOS 26 or newer" src="https://img.shields.io/badge/iOS-26%2B-0A84FF?style=for-the-badge&logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5%20%2F%20Xcode%2026-F05138?style=for-the-badge&logo=swift&logoColor=white">
  <img alt="Native SwiftUI and UIKit" src="https://img.shields.io/badge/Native-Liquid%20Glass-7C3AED?style=for-the-badge">
  <img alt="PolyForm Shield" src="https://img.shields.io/badge/License-PolyForm%20Shield-34C759?style=for-the-badge">
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#features">Features</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#download">Download</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#privacy">Privacy</a>
</p>

---

## Screenshots

<table>
  <tr>
    <td><img src="docs/images/keyboard-actions.png" alt="Plyph keyboard actions in Apple Notes"></td>
    <td><img src="docs/images/keyboard-review.png" alt="Reviewing corrected text before replacement"></td>
  </tr>
  <tr>
    <td align="center">Keyboard actions</td>
    <td align="center">Review before replacing</td>
  </tr>
  <tr>
    <td><img src="docs/images/keyboard-corrected.png" alt="Corrected text in Apple Notes"></td>
    <td><img src="docs/images/editor.png" alt="Plyph editor"></td>
  </tr>
  <tr>
    <td align="center">Custom keyboard</td>
    <td align="center">Editor</td>
  </tr>
  <tr>
    <td><img src="docs/images/custom-actions.png" alt="Creating a custom action"></td>
    <td><img src="docs/images/settings.png" alt="Plyph settings"></td>
  </tr>
  <tr>
    <td align="center">Custom actions</td>
    <td align="center">Settings</td>
  </tr>
</table>

## How Plyph works

Configure a provider in the app, enable the Plyph keyboard, and select text in any editable field. Plyph can correct or rewrite the selection, answer a question about it, refine results in place, or run one of your custom actions. Review inline diffs and revisions before replacing, or undo a replacement in one tap.

## Features

- **Native iOS 26 Liquid Glass keyboard** — transparent glass container, continuous rounded letter keys, capsule modifier/space/return keys, contextual SF Symbol return keys (`checkmark`, `magnifyingglass`, `arrow.up`, `return`), long-press accented characters, accelerating word delete, spacebar trackpad cursor, and double-space period.
- **Tuned Taptic Engine haptics & key clicks** — view-bound iOS 26 feedback generators with calibrated intensity profiles (Light / Standard / Crisp), distinct key vs. modifier vs. cursor haptics, and optional native system key click sounds.
- **Keyboard actions & smart workflow** — compact floating Liquid Glass action bar, Ask AI composer, inline green/red word diffs, Markdown preview, revision switcher, 1-tap quick refinements (`Shorter`, `Clearer`, `Formal`, `Casual`, `Fix grammar`), conversational follow-ups, customizable output behaviors, and 1-tap Undo after replacement.
- **Offline Action Library** — browse 30+ bundled ready-made actions across Writing, Communication, Reading, Development, Translation, and Productivity, then install editable copies to your collection.
- **Custom actions with icons & rules** — customize SF Symbol icons, output behaviors, personal context inclusion, visibility conditions (single word, URL, email, code, length), per-action providers/models, and token limit presets.
- **Local History (opt-in)** — keep searchable, pinned, time-grouped history shared between the keyboard and main app with diff inspection and one-tap reopen in Editor.
- **Personalization** — configure background context ("About you & preferences") and toggle it per built-in or custom action alongside `${selection}`, `${language}`, `${tone}`, and `${style}` prompt variables.
- **Broad provider choice** — Ollama, ChatGPT Account (OAuth), Groq, Cloudflare Workers AI, Gemini, OpenRouter, Cerebras, OpenAI, Vercel AI Gateway, B.AI, plus multiple saved Custom OpenAI-Compatible endpoints (presets for LM Studio, Mistral, DeepSeek, Together AI, xAI) with custom headers and advanced parameters.
- **Multiple keyboard layouts** — English, German, Arabic, French, Spanish, Italian, Portuguese, Dutch, Turkish, and Russian with drag-to-reorder language cycling.
- **Private credentials** — API keys, custom headers, and OAuth tokens are stored in the iOS Keychain and shared only between the Plyph app and keyboard extension.

## Getting started

1. Open Plyph and configure a provider and model. Add an API key or sign in with your ChatGPT account when required.
2. Open **Settings > General > Keyboard > Keyboards > Add New Keyboard**.
3. Select **Plyph**.
4. Open the Plyph keyboard entry and enable **Allow Full Access**.
5. Select text in an editable field, switch to Plyph, and choose an action.

Some apps do not expose selected text to third-party keyboards. Use **All** to process surrounding text, or copy the text first and use **Ask** or a clipboard action.

## Requirements

- iOS 26 or newer
- Xcode 26 or newer when building from source
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) when building from source
- A configured provider or reachable local Ollama server

## Download

Download the latest `Plyph.ipa` from [GitHub Releases](https://github.com/ubaimutl/Plyph-IOS/releases/latest).

The release also includes `Plyph.ipa.sha256` for verifying the download:

```sh
shasum -a 256 -c Plyph.ipa.sha256
```

The IPA is ad-hoc signed and intended to be re-signed by SideStore or AltStore.

### Install with SideStore

1. In SideStore, enable **Use Main App's Provisioning Profile for App Extensions**.
2. Import `Plyph.ipa` and keep the keyboard extension when SideStore signs the app.
3. Refresh Plyph through SideStore before the development profile expires.

Using the main app's provisioning profile for extensions is recommended so Plyph and its keyboard extension can use one App ID.

### Install with AltStore

1. Open **My Apps**, tap **+**, and select `Plyph.ipa`.
2. Keep the app extension when AltStore asks. Removing it also removes the Plyph keyboard.
3. AltStore normally registers a separate App ID for the keyboard extension, so make sure an App ID slot is available.
4. Refresh Plyph through AltStore before the development profile expires.

After installation, open Plyph once and then follow the keyboard setup steps under [Getting started](#getting-started).

## GitHub Actions builds

The `Build Plyph iOS IPA` workflow builds the latest version from `main` on `macos-26` with Xcode 26 and runs `PlyphTests`.

Development builds are available as the **Plyph-iOS** artifact on completed workflow runs. Each artifact contains:

- `Plyph.ipa`
- `Plyph.ipa.sha256`

## Build from source

Clone the repository and generate the Xcode project:

```sh
git clone https://github.com/ubaimutl/Plyph-IOS.git
cd Plyph-IOS
brew install xcodegen
xcodegen generate
open Plyph.xcodeproj
```

Choose the `Plyph` scheme and run it on an iPhone or iPad running iOS 26+. The app and keyboard extension use an App Group and shared Keychain access group, so your signing team must support both entitlements.

To create an ad-hoc-signed IPA for sideloading:

```sh
./scripts/build-ipa.sh
```

The resulting file is written to `build/Plyph.ipa`.

## Privacy

Plyph has no account system, analytics, telemetry, accessibility service, or background clipboard monitoring. API keys stay in the iOS Keychain. Text is sent only when you choose an action, directly to the configured provider. Local history is off by default and stored privately on-device only when enabled.

The keyboard requires **Allow Full Access** for network requests, Taptic Engine haptics, and access to settings shared with the main app. A local Ollama server must be reachable from the iPhone; `127.0.0.1` refers to the iPhone itself.

## License

Plyph is source-available under the [PolyForm Shield License 1.0.0](LICENSE).

You may view, modify, use, and redistribute the source subject to the license terms, but the software may not be used to provide a product that competes with Plyph or another product provided using Plyph.

Portions of the keyboard architecture were originally adapted from Dictus iOS and remain available under the Dictus MIT License. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
