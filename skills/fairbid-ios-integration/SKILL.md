---
name: fairbid-ios-integration
description: >-
  Time-to-First-Impression (TTFI) integration skill for Digital Turbine FairBid iOS SDK (3.68.1).
  Use whenever a developer or publisher wants to integrate FairBid ads (Banner, MREC, Interstitial,
  Rewarded, Native, Native Feed), add mediated third-party iOS ad networks (AdMob, Pangle, AppLovin,
  Meta, IronSource, Verve, InMobi, Mintegral, Liftoff, UnityAds, etc.) via Swift Package Manager,
  configure Info.plist (SKAdNetworkItems, ATT, ATS, GADApplicationIdentifier), migrate from another
  mediation SDK, or reach and verify a live first ad impression (`bannerDidShow` / `interstitialDidShow` /
  `rewardedDidShow` / `nativeAdDidShow`) as fast as possible on iOS (Swift, Objective-C, UIKit, or SwiftUI).
---

# FairBid iOS Integration Skill — Time to First Impression (TTFI)

**Objective:** Take any iOS project (UIKit or SwiftUI, Swift or Objective-C) from prompt to **verified First Impression** in minimum wall-clock time with zero Xcode build loops, zero silent Swift delegate-bridging bugs, and zero `-ObjC` / `Info.plist` startup crashes.

**Target SDK:** `3.68.1` | **Min iOS:** `15.0` | **Distribution:** Swift Package Manager (`https://github.com/DigitalTurbine/FairBid-iOS-SPM`) | **Skill Version:** `3.0`

---

## Strict Operating Rules

1. **Always follow the 5-Stage TTFI State Machine in order.** Never skip Stage 0 (`preflight_ios.sh`), never wire ad UI before Stage 1 builds cleanly (`xcodebuild`), and never declare completion before Stage 4 (`verify_ttfi_ios.sh`).
2. **Progressive disclosure — read only the references you need:**
   - Always apply `references/setup-and-spm.md` for SPM, `-ObjC`, `Info.plist`, iOS `15.0+`, and existing-mediation decisions.
   - Read `references/networks-tpn.md` only when `## Networks` is present.
   - Read `references/formats-standard.md` only when `BANNER`, `MREC`, `INTERSTITIAL`, or `REWARDED` placements are requested.
   - Read `references/formats-native.md` only when `NATIVE` or `NATIVE (FEED)` / `NATIVE_FEED` placements are requested.
   - Read `references/privacy-consent.md` for GDPR/LGPD/CCPA/COPPA/TCF Purpose 1/ATT wiring.
   - Read `references/troubleshooting-ttfi.md` whenever an `xcodebuild` failure, simulator crash, or `NO_FILL` occurs.
3. **Never fall for verified FairBid iOS API & Swift-bridging traps:**
   - **Mandatory `-ObjC` linker flag:** App target `OTHER_LDFLAGS` **must** contain `-ObjC`. Without it, `FairBid.start(...)` fails with `FMPAdapter not found.` or logs `FairBid detected that an Objective-C category wasn't loaded.`
   - **Swift Package Manager preferred (`FairBid-iOS-SPM`):** Integrate via **Swift Package Manager** (`https://github.com/DigitalTurbine/FairBid-iOS-SPM`, product `FairBidSDK`). CocoaPods is deprecated in favor of SPM; remove existing `pod 'FairBidSDK'` entries when migrating to avoid duplicate symbols.
   - **Exact Swift delegate names (Objective-C bridging traps that compile silently and NEVER fire if misnamed!):**
     - Banner failure: `bannerDidFail(toLoad placementId: String, withError error: Error)` *(NOT `bannerDidFailToLoad`!)*
     - Interstitial failure: `interstitialDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)` *(NOT `interstitialDidFailToShow`!)*
     - Rewarded failure: `rewardedDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)` *(NOT `rewardedDidFailToShow`!)*
     - Banner show: `FYBBanner.show(in: view, options: options)` *(NOT `showBanner(in:options:)`!)*
     - Uppercase Swift enum cases: `FYBBannerSize.MREC`, `FYBMediatedNetwork.GAM`
     - Logging enum: `FYBLoggingLevel` (`.silent`, `.error`, `.info`, `.verbose`) on `FYBStartOptions.logLevel` *(NO `FYBLogLevel`, NO `FairBid.setLogLevel`!)*
     - Mediation delegate protocol: `FairBidDelegate` *(NOT `FYBMediationDelegate`!)* — all 4 methods are **required**.
     - COPPA flag: `options.isChild = true` on `FYBStartOptions` *(NOT `FairBid.user()`!)*
   - **Verified Native API:** `FYBNative.request(_:delegate:options:)`, concrete `FYBNativeAdView` (`UIView` subclass, NOT a protocol), `adView.setNativeAd(nativeAd)`, `adView.destroy()`, `nativeAd.callToAction` *(NOT `callToActionText`)*, `nativeAd.delegate = self`. `FYBNative.delegate`, `FYBNative.destroy(_:)`, and `nativeAd.bind(to:)` **do not exist**.
4. **Numeric Placement IDs & Placeholders:**
   - Parse `App ID`, `Platform`, `Placements`, and optional `Networks` from the user prompt.
   - If the user omitted an App ID or Placement IDs, use `"YOUR_APP_ID_HERE"` (and `"YOUR_<FORMAT>_PLACEMENT_ID"`) marked with clear `// TODO: Replace with your FairBid Console ID` comments and surface a prominent reminder in the final report.

---

## The 5-Stage TTFI State Machine

### Stage 0 — 10-Second Deterministic Pre-Flight (Mandatory)

Run the bundled pre-flight script from the project root **before editing any file**:

```bash
bash <skill-dir>/scripts/preflight_ios.sh .
```

Use its output to lock in:
- Project type (`.xcworkspace`, `.xcodeproj`, or SwiftPM `Package.swift`), target name, and Bundle Identifier (cross-check against FairBid Console Bundle ID).
- Deployment target (`IPHONEOS_DEPLOYMENT_TARGET < 15.0` is a **[BLOCKER]** — raise to `15.0+`).
- Linker flag status (`-ObjC` missing from `OTHER_LDFLAGS` is a **[BLOCKER]**).
- Primary language (`swift` / `objc`) and UI stack (`swiftui`, `uikit`, `hybrid-swiftui-uikit`).
- `Info.plist` checks (`NSUserTrackingUsageDescription`, `NSAppTransportSecurity`, `SKAdNetworkItems`, `GADApplicationIdentifier`).
- Existing competing mediation (`AppLovinSDK`, `IronSource`/`LevelPlay`, `GoogleMobileAds`) or legacy CocoaPods `FairBidSDK`.
- Available iOS Simulators (`xcrun simctl`) for Stage 4 live TTFI measurement.

**Missing Configuration Handling (when App ID / Placements / Networks are not all in the prompt):**
- Ask the developer in one concise message for their FairBid App ID, Placement IDs, and mediated Networks (from **DT Console → Monetization → App Management**), or wire `"YOUR_APP_ID_HERE"` / placeholder placement IDs marked with `TODO` comments and guide them to validate adapters and test fills in `FairBid.presentTestSuite()`.

---

### Stage 1 — Atomic SPM Dependencies, `-ObjC`, `Info.plist` & First Build Gate

Follow `references/setup-and-spm.md` (and `references/networks-tpn.md` if `## Networks` is present):

1. **Resolve existing mediation / CocoaPods blockers first:**
   - Remove legacy `pod 'FairBidSDK'` / `Fyber_FMPAdapter` / `AppLovinMediationFyberAdapter` if migrating to SPM `3.68.1`.
   - If competing mediation (`AppLovinSDK` MAX, `IronSource`/`LevelPlay`) is present and the user did not explicitly request dual-stack fallback, prefer a clean migration to FairBid.
2. **Add FairBid iOS SDK `3.68.1` via Swift Package Manager:**
   - Package URL: `https://github.com/DigitalTurbine/FairBid-iOS-SPM` (`exact: "3.68.1"`), Product: `FairBidSDK` (automatically re-exports `FMPAdapter` / DT Exchange).
   - Ensure `IPHONEOS_DEPLOYMENT_TARGET = 15.0` (or higher).
   - Add **`-ObjC`** to `OTHER_LDFLAGS` on the app target.
3. **Resolve `## Networks` deterministically from DT's public `adapters_list.xml`:**
   ```bash
   python3 <skill-dir>/scripts/resolve_networks_ios.py \
     --networks "<comma-separated list>" \
     --sdk 3.68.1 \
     --format spm
   ```
   Apply **all outputs**: SPM packages, merged deduplicated `SKAdNetworkItems`, `NSAppTransportSecurity`, and `GADApplicationIdentifier` (using Google's crash-safe iOS test App ID `ca-app-pub-3940256099942544~1458002511` with a `TODO` if the publisher hasn't provided their production AdMob App ID yet).
4. **Add `NSUserTrackingUsageDescription`** to `Info.plist` for ATT / IDFA support.
5. **Compile Gate #1 (Mandatory before writing ad UI):**
   Run `xcodebuild -scheme <Scheme> -destination 'generic/platform=iOS Simulator' build` (or `-workspace` if workspace exists). Resolve any SPM, signing, deployment target, or plist issue before moving to Stage 2.

---

### Stage 2 — SDK Start, Privacy/ATT & TTFI Observability

Initialize FairBid as early as possible (`AppDelegate.application(_:didFinishLaunchingWithOptions:)` or SwiftUI `@main App.init()`), using `OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")` so `verify_ttfi_ios.sh` captures both FairBid SDK logs and structured TTFI markers on one unified `os_log` stream:

```swift
import FairBidSDK
import os

private let ttfiLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")

func startFairBid() {
    applyPrivacyConsent() // see references/privacy-consent.md
    os_log("SDK_START appId=%{public}@", log: ttfiLog, type: .info, fairBidAppId)

    let options = FYBStartOptions()
    #if DEBUG
    options.logLevel = .verbose
    #endif

    FairBid.delegate = self
    FairBid.start(withAppId: fairBidAppId, options: options)
}

// Required FairBidDelegate methods:
func mediationStarted() {
    os_log("MEDIATION_STARTED", log: ttfiLog, type: .info)
}
func mediationFailedToStartWithError(_ error: Error) {
    os_log("MEDIATION_FAILED msg=%{public}@", log: ttfiLog, type: .error, error.localizedDescription)
}
func networkStarted(_ network: FYBMediatedNetwork) {
    os_log("NETWORK_STARTED network=%{public}d", log: ttfiLog, type: .info, network.rawValue)
}
func network(_ network: FYBMediatedNetwork, failedToStartWithError error: Error) {
    os_log("NETWORK_FAILED network=%{public}d msg=%{public}@", log: ttfiLog, type: .default, network.rawValue, error.localizedDescription)
}
```

**Fast Debug Verification Hook:** In `#if DEBUG` builds, expose a non-intrusive trigger for `FairBid.presentTestSuite()` so the publisher can verify all mediated networks and trigger one-tap test fills.

---

### Stage 3 — First-Impression-First Format Wiring

Load **only** the format reference(s) needed for the prompt's placements:
- **`BANNER`, `MREC`, `INTERSTITIAL`, `REWARDED`** → read `references/formats-standard.md` (UIKit, SwiftUI `UIViewRepresentable`, and Objective-C).
- **`NATIVE`, `NATIVE (FEED)` / `NATIVE_FEED`** → read `references/formats-native.md` (Single-Slot `FYBNativeAdView`, SwiftUI wrapper, and `UITableView`/`UICollectionView` feed).

**TTFI Wiring Principles:**
- Request/show `BANNER`, `MREC`, or single-slot `NATIVE` automatically when the initial screen appears (or inside `mediationStarted()`) so First Impression fires immediately without extra taps.
- Preload `FYBInterstitial.request(id)` / `FYBRewarded.request(id)` right after `FairBid.start(...)` (note: FairBid auto-requests fullscreen formats after dismiss by default).
- Emit `os_log(..., log: ttfiLog, ...)` markers with `%{public}@` for `AD_AVAILABLE`, `FIRST_IMPRESSION` (in `*DidShow`), and `AD_UNAVAILABLE` / `AD_ERROR`.

---

### Stage 4 — Automated TTFI Verification Gate (Mandatory)

Run the verifier before finishing:

```bash
# Static audit + iOS Simulator xcodebuild:
bash <skill-dir>/scripts/verify_ttfi_ios.sh . --build

# Full live iOS Simulator TTFI verification (boot + install + launch + os_log stream):
bash <skill-dir>/scripts/verify_ttfi_ios.sh . --sim --timeout=25
```

- Every `[FAIL]` in Gate 1 or Gate 2 **must** be fixed before reporting completion.
- If Gate 3 (`--sim`) diagnoses a blocker (`FMPAdapter not found`, missing `-ObjC`, `TCF Purpose 1`, `GADApplicationIdentifier`, `NO_FILL`), consult `references/troubleshooting-ttfi.md`.

---

## Final Output Format (Always Include)

Return a concise **TTFI Integration Report**:
1. **TTFI Verification Status:** Gate 1 (Static), Gate 2 (`xcodebuild`), Gate 3 (Live Simulator — exact ms from `SDK_START` → `MEDIATION_STARTED` → `AD_AVAILABLE` → `FIRST_IMPRESSION`).
2. **Files Modified:** Exact paths and what changed.
3. **Configuration Applied:** FairBid iOS SDK (`3.68.1`), App ID, Bundle ID, Placements, SPM Networks + `SKAdNetworkItems` merged.
4. **Actionable Reminders:** Replace test/placeholder App ID or Google test `GADApplicationIdentifier`, confirm Bundle ID in FairBid Console, wire CMP values, and how to invoke `FairBid.presentTestSuite()`.
