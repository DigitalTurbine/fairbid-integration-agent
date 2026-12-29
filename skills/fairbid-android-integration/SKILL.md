---
name: fairbid-android-integration
description: >-
  Time-to-First-Impression (TTFI) integration skill for Digital Turbine FairBid Android SDK (3.68.1).
  Use whenever a developer or publisher wants to integrate FairBid ads (Banner, MREC, Interstitial,
  Rewarded, Native, Native Feed), add mediated third-party ad networks (AdMob, Pangle, AppLovin, Meta,
  IronSource, Verve, InMobi, Mintegral, Liftoff, UnityAds, etc.), migrate from another mediation SDK,
  or reach and verify a live first ad impression (`onShow`) as fast as possible on Android (Kotlin, Java,
  XML Views, or Jetpack Compose).
---

# FairBid Android Integration Skill — Time to First Impression (TTFI)

**Objective:** Take any Android project from prompt to **verified First Impression (`onShow`)** in minimum wall-clock time with zero build loops, zero hallucinated APIs, and zero runtime mediation crashes.

**Target SDK:** `3.68.1` | **Skill Version:** `3.0` | **Platforms:** Kotlin & Java | XML Views, Jetpack Compose, & WebView Games

---

## Strict Operating Rules

1. **Always follow the 5-Stage TTFI State Machine in order.** Never skip Stage 0 (`preflight.sh`), never wire ad UI before Stage 1 builds cleanly, and never declare completion before Stage 4 (`verify_ttfi.sh`).
2. **Progressive disclosure — read only the references you need:**
   - Always apply `references/setup-and-gradle.md` for Gradle/Manifest/ProGuard/existing-mediation decisions.
   - Read `references/networks-tpn.md` only when `## Networks` is present.
   - Read `references/formats-standard.md` only when `BANNER`, `MREC`, `INTERSTITIAL`, or `REWARDED` placements are requested.
   - Read `references/formats-native.md` only when `NATIVE` or `NATIVE (FEED)` / `NATIVE_FEED` placements are requested.
   - Read `references/privacy-consent.md` for consent wiring (GDPR/CCPA/LGPD/TCF Purpose 1).
   - Read `references/troubleshooting-ttfi.md` whenever a build error, runtime failure, or `NO_FILL` occurs.
3. **Never invent packages or APIs.** Exact FairBid packages:
   - `com.fyber.FairBid` *(NOT `com.fyber.fairbid.sdk.FairBid`)*
   - `com.fyber.fairbid.user.UserInfo`
   - `com.fyber.fairbid.ads.{Banner, Interstitial, Rewarded, Native, FairBidListener, ImpressionData, RequestFailure}`
   - `com.fyber.fairbid.ads.mediation.MediatedNetwork`
   - `com.fyber.fairbid.ads.banner.{BannerOptions, BannerSize, BannerError, BannerListener}`
   - `com.fyber.fairbid.ads.interstitial.InterstitialListener`
   - `com.fyber.fairbid.ads.rewarded.RewardedListener`
   - `com.fyber.fairbid.ads.nativead.{NativeAd, NativeAdError, NativeAdListener, NativeAdLoadListener, NativeAdView}`
   - **CRITICAL Native rule:** `com.fyber.fairbid.ads.Native` has **only** `Native.request(placementId, loadListener)` (and `impressionDepth`/`notifyLoss`). `Native.show`, `Native.getAdView`, `Native.isAvailable`, `Native.destroy`, and `NativeOptions` **do not exist**.
4. **Numeric Placement IDs & App ID:**
   - Parse `App ID` (or `App Key`), `Platform`, `Placements` (`<id> (BANNER|MREC|INTERSTITIAL|REWARDED|NATIVE|NATIVE (FEED)|NATIVE_FEED)`), and optional `Networks` from the user prompt.
   - FairBid placement IDs are numeric strings (e.g. `"123456"`). If non-numeric IDs are given, note them in a reminder to replace from the FairBid Console.
   - If the user omitted an App ID or Placement IDs, use `"YOUR_APP_ID_HERE"` (and `"YOUR_<FORMAT>_PLACEMENT_ID"`) marked with clear `// TODO: Replace with your FairBid Console ID` comments and surface a prominent reminder in the final report.
5. **Existing Mediation Guard (Proven #1 TTFI Blocker):**
   - Never blindly layer FairBid on top of local `fyber-marketplace-*.aar` / `omsdk-*.aar` or globally exclude `marketplace-sdk` / `om-sdk` — that breaks Gradle plugin class injection and causes FairBid to disable itself at runtime.
   - Follow the exact decision matrix in `references/setup-and-gradle.md`.

---

## The 5-Stage TTFI State Machine

### Stage 0 — 10-Second Deterministic Pre-Flight (Mandatory)

Run the bundled pre-flight script from the project root **before editing any file**:

```bash
bash <skill-dir>/scripts/preflight.sh .
```

Use its output to lock in:
- App module (`:app`, `:android`, etc.), build DSL (`kts` / `groovy`), and Version Catalog (`gradle/libs.versions.toml`).
- Kotlin version (`< 2.1.0` requires a single-shot upgrade to `2.1.0`), AGP/Gradle versions, and `minSdk` (`23+` required for Native Ads and modern TPNs).
- `applicationId` (cross-check against Bundle ID if user supplied one — a mismatch causes `NO_FILL`).
- UI stack (`xml-views`, `jetpack-compose`, `hybrid-compose-xml`, `xml-webview`) and launcher `Activity`.
- Any **[BLOCKER]** (local `fyber-marketplace`/`omsdk` AARs, competing mediation SDKs, global excludes).
- Whether an Android device/emulator is connected via `adb` for Stage 4 live TTFI measurement.

**Missing Configuration Handling (when App ID / Placements / Networks are not all in the prompt):**
- Ask the developer in one concise message for their FairBid App ID, Placement IDs, and mediated Networks (from **DT Console → Monetization → App Management**), or wire `"YOUR_APP_ID_HERE"` / placeholder placement IDs marked with `TODO` comments and guide them to validate adapters and test fills in `FairBid.showTestSuite(activity)`.

---

### Stage 1 — Atomic Dependencies, Networks & First Build Gate

Follow `references/setup-and-gradle.md` (and `references/networks-tpn.md` if `## Networks` is present):

1. **Resolve existing mediation / AAR blockers first:**
   - Remove duplicate local `fyber-marketplace-*.aar` and `omsdk-*.aar` (FairBid bundles DT Exchange and OM SDK).
   - If competing mediation (AppLovin MAX, IronSource/LevelPlay, CloudX) is present and the user did **not** explicitly ask for dual-stack fallback, prefer migrating cleanly to FairBid (or ask before leaving two mediation stacks competing). If dual-stack fallback is explicitly requested, follow the isolation rules in `references/setup-and-gradle.md`.
2. **Add FairBid SDK `3.68.1`:**
   - Preferred: apply Gradle plugin `com.fyber.fairbid-sdk-plugin` version `3.68.1` (auto-adds `fairbid-sdk`, generates `InjectionStatus`, eliminates plugin warnings, and powers accurate Test Suite diagnostics).
   - Fallback (if plugin resolution conflicts with custom build setups): add `implementation("com.fyber:fairbid-sdk:3.68.1")` directly.
   - Upgrade Kotlin directly to `2.1.0` in one step if `< 2.1.0` (do not step through intermediate versions). Ensure `mavenCentral()` and `google()` are configured and `minSdk >= 23`.
3. **Resolve `## Networks` deterministically (never guess versions or Groovy/KTS syntax):**
   ```bash
   python3 <skill-dir>/scripts/resolve_networks.py \
     --networks "<comma-separated list>" \
     --sdk 3.68.1 \
     --dsl <kts|groovy|toml>
   ```
   Apply **all four** outputs: Maven repositories, Maven dependencies, `<manifest-updates-root>` (inside `<manifest>`), and `<manifest-updates-application>` (inside `<application>`).
   - For AdMob/GAM, never leave `ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy` in `AndroidManifest.xml` (crashes at launch). Use the publisher's real AdMob App ID if provided, or Google's crash-safe test App ID (`ca-app-pub-3940256099942544~3347511713`) with a clear `TODO` comment so First Impression works immediately.
4. **Manifest permissions & ProGuard:**
   - Ensure `xmlns:tools="http://schemas.android.com/tools"`, `INTERNET`, and `ACCESS_NETWORK_STATE` are in `AndroidManifest.xml`.
   - Add FairBid ProGuard keep rules (`-keep class com.fyber.** { *; }`) in `proguard-rules.pro`.
5. **Compile Gate #1 (Mandatory before writing ad UI):**
   Run `./gradlew :<module>:assembleDebug` now. Resolve any Gradle, Kotlin, duplicate-class, or Manifest merger error before moving to Stage 2.

---

### Stage 2 — SDK Start, Privacy Wiring & TTFI Observability

Initialize FairBid in the launcher **`Activity.onCreate(savedInstanceState)`** (passing the `Activity` instance `this`, **not** `Application`) **before** any ad request, with `FairBidListener` and `FairBidTTFI` structured log markers:

```kotlin
// Inside LauncherActivity.onCreate(savedInstanceState: Bundle?):
applyPrivacyConsent(this) // see references/privacy-consent.md
Log.d("FairBidTTFI", "SDK_START appId=$FAIRBID_APP_ID")

FairBid.configureForAppId(FAIRBID_APP_ID)
    .withFairBidListener(object : FairBidListener {
        override fun mediationStarted() {
            Log.d("FairBidTTFI", "MEDIATION_STARTED")
        }
        override fun mediationFailedToStart(errorMessage: String, errorCode: Int) {
            Log.e("FairBidTTFI", "MEDIATION_FAILED code=$errorCode msg=$errorMessage")
        }
        override fun onNetworkStarted(network: MediatedNetwork) {
            Log.d("FairBidTTFI", "NETWORK_STARTED name=${network.name} version=${network.version}")
        }
        override fun onNetworkFailedToStart(network: MediatedNetwork, errorMessage: String) {
            Log.w("FairBidTTFI", "NETWORK_FAILED name=${network.name} msg=$errorMessage")
        }
    })
    .apply { if (BuildConfig.DEBUG) enableLogs() }
    .start(this)
```

**Fast Debug Verification Hook:** In `DEBUG` builds, wire a non-intrusive way to launch `FairBid.showTestSuite(this)` (e.g., an optional debug menu item / shake / debug button if the app already has a debug/menu area, or a helper method) so the publisher can inspect all adapters and trigger test fills in one tap.

---

### Stage 3 — First-Impression-First Format Wiring

Load **only** the format reference(s) needed for the prompt's placements:
- **`BANNER`, `MREC`, `INTERSTITIAL`, `REWARDED`** → read `references/formats-standard.md` (includes Kotlin, Java, and Jetpack Compose patterns).
- **`NATIVE`, `NATIVE (FEED)` / `NATIVE_FEED`** → read `references/formats-native.md` (includes Single-Slot, Scrollable Feed `RecyclerView`, Icon-Only guard, and Jetpack Compose wrapper).

**TTFI Wiring Principles:**
- **Immediate first impression path:** If `BANNER` or `MREC` or single-slot `NATIVE` is requested, request/show it automatically as soon as the launcher screen is ready so the first impression fires on launch without extra taps.
- **Preload fullscreen formats early:** Set `InterstitialListener` / `RewardedListener` and call `Interstitial.request(id)` / `Rewarded.request(id)` right after `FairBid.start(this)` (note: FairBid auto-requests interstitials/rewarded after hide by default unless `disableAutoRequesting()` is set).
- **Log structured TTFI markers in every listener:**
  - `Log.d("FairBidTTFI", "AD_AVAILABLE format=<FMT> placement=$placementId")` in `onAvailable` / `onLoad`
  - `Log.d("FairBidTTFI", "FIRST_IMPRESSION format=<FMT> placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}")` in `onShow`
  - `Log.w("FairBidTTFI", "AD_UNAVAILABLE format=<FMT> placement=$placementId reason=...")` in `onUnavailable` / `onError` / `onFailedToLoad`
- **Context-aware UX when no ad slots exist:** Place banners cleanly at a consistent edge (or dedicated container), add a visible Rewarded CTA ("Watch ad to continue" / "Watch ad for reward") with a clear `TODO` in `onCompletion(userRewarded = true)`, and for `NATIVE (FEED)` wire into an existing `RecyclerView` or add a reachable Native Feed screen.

---

### Stage 4 — Automated TTFI Verification Gate (Mandatory)

Run the verifier before finishing:

```bash
# Static audit + Gradle debug build:
bash <skill-dir>/scripts/verify_ttfi.sh . --build

# If an Android device/emulator was detected in Stage 0, run live TTFI verification:
bash <skill-dir>/scripts/verify_ttfi.sh . --adb --timeout=25
```

- Every `[FAIL]` in Gate 1 or Gate 2 **must** be fixed before reporting completion.
- If Gate 3 (`--adb`) runs and diagnoses a blocker (`TCF Purpose 1`, `BAD_CREDENTIALS`, `Invalid application ID`, `NO_FILL`, etc.), consult `references/troubleshooting-ttfi.md` and resolve or report the exact dashboard/device action needed.

---

## Final Output Format (Always Include)

Return a concise **TTFI Integration Report**:

1. **TTFI Verification Status:** Gate 1 (Static), Gate 2 (Build), Gate 3 (Live ADB — exact Time-to-First-Impression in ms if device connected, or next command to verify on device).
2. **Files Modified:** Exact paths and what changed.
3. **Configuration Applied:** FairBid SDK version (`3.68.1`), App ID, `applicationId`, Placements (ID + format), Networks resolved from `adapters_list.xml`.
4. **Actionable Reminders (Only What Still Needs Publisher Input):** e.g., replace `YOUR_APP_ID_HERE` or Google test AdMob App ID, verify `applicationId` matches FairBid Console, wire CMP values into `applyPrivacyConsent()`, and how to open `FairBid.showTestSuite(this)` in debug builds.
