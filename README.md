# Digital Turbine FairBid Integration Agent

[![CI](https://github.com/DigitalTurbine/fairbid-integration-agent/actions/workflows/ci.yml/badge.svg)](https://github.com/DigitalTurbine/fairbid-integration-agent/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

Official AI coding skills and verification toolkits for integrating the **Digital Turbine FairBid SDK (`3.68.1`)** into **Android** (Kotlin/Java, XML Views, Jetpack Compose) and **iOS** (Swift/Objective-C, UIKit, SwiftUI via Swift Package Manager) apps — from project setup and mediated ad networks to a verified first ad impression.

## Supported AI Coding Assistants

| Assistant / Tool | Installed Files |
|---|---|
| **Claude Code** | `.claude/skills/fairbid-{android,ios}-integration/` |
| **Cursor** | `.cursor/rules/fairbid-{android,ios}-integration.mdc` |
| **Antigravity / Codex / OpenCode** | `.agents/skills/fairbid-{android,ios}-integration/` |
| **Any LLM / Manual Prompt** | Standalone `FAIRBID_ANDROID_AGENT.md` & `FAIRBID_IOS_AGENT.md` |

---

## Prerequisites

- Your **FairBid App ID** and **Placement IDs** from the Digital Turbine Console (*Monetization → App Management*).
- **Local tooling:** `bash`, `curl`, and `python3` (Python 3 standard library only — no external packages required) for the installer and helper scripts.
- **Android:** Gradle / Android Studio project, Kotlin `2.1.0+` (for Kotlin apps), and `minSdk 23+` recommended (required for Native Ads and modern mediated networks).
- **iOS:** Xcode project or Swift Package with **iOS `15.0+`** deployment target (this workflow integrates FairBid iOS `3.68.1` via Swift Package Manager).

---

## Quick Start

### 1. Install into your app repository

Run from your project root. The installer automatically detects Android, iOS, or dual-platform repositories (including nested `android/` and `ios/` folders):

```bash
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --all
```

<details>
<summary>Additional installer options (platform-specific, single tool, or global install)</summary>

```bash
# Install for a specific platform:
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --all --android
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --all --ios
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --all --both

# Install for a single coding assistant (--claude, --cursor, --agents, or --global):
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --claude
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --cursor
curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --global
```

</details>

### 2. Run the integration prompt in your AI assistant

Paste this prompt into Claude Code, Cursor, Antigravity, Codex, or your preferred AI coding assistant (keep only the placements and mediated networks you use):

```markdown
Integrate FairBid SDK into this Android (or iOS) app. Follow the FairBid integration skill instructions.

## App Configuration
- App ID: YOUR_FAIRBID_APP_ID
- Platform: Android   # or iOS

## Placements
- 12345 (BANNER)
- 12346 (MREC)
- 12347 (INTERSTITIAL)
- 12348 (REWARDED)
- 12349 (NATIVE)
- 12350 (NATIVE (FEED))

## Networks
- DT Exchange
- AdMob
- Pangle
```

### 3. Verify build & first ad impression

The agent automatically runs static checks, builds your app, and can verify live ad delivery on a connected Android device/emulator or iOS Simulator. You can also run the verification scripts directly at any time:

```bash
# Android — static audit + debug build (or --adb for live device/emulator verification):
bash .fairbid/scripts/verify_ttfi.sh . --build
bash .fairbid/scripts/verify_ttfi.sh . --adb --timeout=25

# iOS — static audit + Simulator build (or --sim for live Simulator verification):
bash .fairbid/scripts/verify_ttfi_ios.sh . --build
bash .fairbid/scripts/verify_ttfi_ios.sh . --sim --timeout=25
```

In debug builds, the integration also wires a helper to launch the built-in **FairBid Test Suite** (`FairBid.showTestSuite(activity)` on Android / `FairBid.presentTestSuite()` on iOS) so you can inspect every mediated network and trigger test fills in one tap.

---

## What the Integration Workflow Covers

| Stage | Android (`fairbid-android-integration`) | iOS (`fairbid-ios-integration`) |
|---|---|---|
| **0. Pre-Flight Scan** | Detects Gradle DSL (`kts` / `groovy` / Version Catalog), Kotlin/AGP versions, Gradle JVM heap, XML vs Jetpack Compose, `applicationId`, duplicate local AARs, and existing mediation SDKs. | Detects `.xcworkspace` / `.xcodeproj` / `Package.swift`, Swift vs Objective-C, UIKit vs SwiftUI, iOS `15.0+` deployment target, required `-ObjC` linker flag, `Info.plist` keys, and existing mediation SDKs. |
| **1. Dependencies & Networks** | Adds `com.fyber.fairbid-sdk-plugin:3.68.1`, resolves FairBid-supported mediated network versions, Maven repositories, and `AndroidManifest.xml` entries from DT's public adapter catalog, and runs a debug compile gate. | Adds `FairBid-iOS-SPM:3.68.1` (`FairBidSDK`), ensures `-ObjC` in `OTHER_LDFLAGS`, resolves supported SPM network packages and deduplicated `SKAdNetworkItems` / `Info.plist` keys, and runs an `xcodebuild` compile gate. |
| **2. SDK Start & Privacy** | Initializes `FairBid` in the launcher `Activity.onCreate()` with lifecycle logging, privacy/consent hooks (GDPR, LGPD, CCPA, COPPA, TCF v2), and debug Test Suite access. | Initializes `FairBid.start(withAppId:options:)` with `FairBidDelegate`, `os_log` markers, privacy/ATT hooks (GDPR, LGPD, CCPA, COPPA, TCF v2, ATT), and debug Test Suite access. |
| **3. Ad Formats** | Banner, MREC, Interstitial, Rewarded, Native, and Native Feed (XML Views, Java, and Jetpack Compose wrappers). | Banner, MREC, Interstitial, Rewarded, Native (`FYBNativeAdView`), and Native Feed (UIKit, SwiftUI `UIViewRepresentable`, and Objective-C). |
| **4. Verification** | Static audit + Gradle debug build + optional live ADB `logcat` verification to first `onShow` impression with automated diagnostics. | Static audit + `xcodebuild` + optional live iOS Simulator `os_log` verification to first `*DidShow` impression with automated diagnostics. |

### Supported Mediated Networks
DT Exchange is bundled in the core FairBid SDK. The bundled network resolver scripts automatically fetch exact FairBid-compatible SDK versions, repositories/SPM packages, manifest permissions, and deduplicated `SKAdNetworkItems` for supported mediated networks including **AdMob / Google Bidding**, **Google Ad Manager**, **Pangle**, **AppLovin**, **Meta Audience Network**, **IronSource / LevelPlay**, **Mintegral**, **Liftoff / Vungle**, **Unity Ads**, **InMobi**, **Verve Group**, **Chartboost**, **Ogury**, **Amazon Publisher Services**, **BIGO Ads**, and **HyprMX**.

---

## Before Releasing to Production

- Replace any placeholder App ID / Placement IDs (and Google's sample AdMob App ID, if inserted during initial testing) with your production values.
- Confirm your Android `applicationId` or iOS `Bundle Identifier` matches the app configured in the Digital Turbine Console.
- Connect your Consent Management Platform (UMP, Usercentrics, OneTrust, etc.) to the generated `applyPrivacyConsent` helper.
- Run **FairBid Test Suite** on a physical device to confirm every mediated network shows green status and fills cleanly.

---

## Resources

- [Digital Turbine Developer Documentation](https://developer.digitalturbine.com/)
- [FairBid iOS Swift Package (`FairBid-iOS-SPM`)](https://github.com/DigitalTurbine/FairBid-iOS-SPM)

---

## Repository Structure & Development

```text
skills/
├── fairbid-android-integration/    # Android modular skill, references, and helper scripts
└── fairbid-ios-integration/        # iOS modular skill, references, and helper scripts
scripts/
├── install.sh                      # Multi-assistant installer
├── build_single_file.py            # Generates FAIRBID_ANDROID_AGENT.md, FAIRBID_IOS_AGENT.md & cursor-rule.mdc
└── bump_sdk_version.py             # Updates target FairBid SDK version across skills
FAIRBID_ANDROID_AGENT.md            # Generated standalone Android agent prompt
FAIRBID_IOS_AGENT.md                # Generated standalone iOS agent prompt
tests/test_tooling.py               # Automated test suite
```

After editing any `SKILL.md` or `references/*.md`, regenerate the standalone prompts and run the test suite:

```bash
python3 scripts/build_single_file.py
python3 scripts/build_single_file.py --check
python3 -m unittest discover -s tests -v
```

## License

Licensed under the [Apache License 2.0](LICENSE).
