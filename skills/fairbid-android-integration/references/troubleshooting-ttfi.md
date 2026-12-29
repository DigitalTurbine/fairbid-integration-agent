# Time-to-First-Impression (TTFI) Rapid Triage Guide

Use this table whenever Gate 1 (Static), Gate 2 (Build), or Gate 3 (Live ADB) reports a failure or an ad does not render.

---

## 1. Fast Diagnostic Commands

```bash
# Force FairBidSDK verbose logs even if enableLogs() wasn't called:
adb shell setprop log.tag.FairBid VERBOSE

# Stream only FairBid TTFI & SDK logs + crashes:
adb logcat -v time FairBidTTFI:V FairBidSDK:V AndroidRuntime:E *:S
```

**Built-in Visual Debugger:** Call `FairBid.showTestSuite(activity)` in `DEBUG` builds to inspect:
1. Whether FairBid started with the right App ID
2. Every mediated network's integration status (green/red — SDK present, manifest valid, credentials configured)
3. One-tap **Test Fill / Request & Show** for every placement configured in the FairBid Console.

---

## 2. Failure → Instant Fix Matrix

| Symptom / Log Message | Root Cause | 1-Step Fix |
|-----------------------|------------|------------|
| `ClassNotFoundException: com.fyber.fairbid.InjectionStatus` | FairBid Gradle plugin missing or broken classpath with local Fyber AARs | Apply `id("com.fyber.fairbid-sdk-plugin") version "3.68.1"` and remove any local `fyber-marketplace-*.aar` / `omsdk-*.aar`. |
| `NoSuchFieldException` on `InjectionStatus` during SDK startup | Global Gradle exclusion stripped `marketplace-sdk` / `om-sdk` | Remove all global `exclude` rules targeting `com.fyber` / `marketplace-sdk` / `om-sdk`, delete duplicate local AARs in `libs/`, rebuild clean. |
| `Duplicate class com.fyber...` or `com.iab.omid...` | Local `fyber-marketplace-*.aar` or `omsdk-*.aar` collides with FairBid's transitive deps | Delete the local AARs from `app/libs/` and remove their `files(...)`/`fileTree` entries; FairBid already bundles DT Exchange & OM SDK. |
| `compiled with an incompatible version of Kotlin` / metadata mismatch | Kotlin plugin `< 2.1.0` | Upgrade Kotlin plugin directly to **`2.1.0`** in root `build.gradle(.kts)` / `settings.gradle(.kts)` / `libs.versions.toml`. |
| `uses-sdk:minSdkVersion <X> cannot be smaller than version <Y> declared in library` | Mediated TPN requires higher `minSdk` than the app | Raise `minSdk` to `23+` (recommended), or if the app must support older OS versions, declare `<uses-sdk tools:overrideLibrary="<offending.pkg>" />` in `AndroidManifest.xml` (FairBid skips starting networks on unsupported OS levels at runtime). |
| `Manifest merger failed` | Conflicting attribute (e.g., `android:label`, `android:icon`, `android:adServicesConfig`) across TPN manifests | Add `xmlns:tools="http://schemas.android.com/tools"` on `<manifest>` and apply the exact `tools:replace="..."` suggested in the Gradle error output. |
| `java.lang.OutOfMemoryError: Java heap space` during `:dexBuilderDebug` or `:debugInjectClasses` | Root `gradle.properties` has no uncommented `-Xmx` (default 512MB) while dexing FairBid plugin + multiple TPNs | Add an uncommented `org.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8` to root `gradle.properties` and rebuild. |
| Gradle 9 build stalls during configuration (`Configuration '...' was resolved during configuration time`) | `org.gradle.configuration-cache=true` conflicts with `com.fyber.fairbid-sdk-plugin` eager resolution | Build with `--no-configuration-cache` (or set `org.gradle.configuration-cache=false` in `gradle.properties`, or switch to direct `implementation("com.fyber:fairbid-sdk:3.68.1")`). |
| `IllegalStateException: The Google Mobile Ads SDK was initialized incorrectly` / `Invalid application ID` | AdMob dependency added without valid `com.google.android.gms.ads.APPLICATION_ID` (or left as `ca-app-pub-xxx~yyy`) | Set publisher's real AdMob App ID, or Google test ID `ca-app-pub-3940256099942544~3347511713` with a `TODO` for immediate TTFI testing. |
| `FairBid needs to be started. Call FairBid.start(...)` | Ad API called before `FairBid.start(activity)`, or SDK disabled itself due to a startup error | Call `FairBid.configureForAppId(appId).start(this)` in launcher `Activity.onCreate()` **before** any `Banner.show` / `Interstitial.request` / `Rewarded.request` / `Native.request`. |
| `FairBid not started! Consent for TCF Purpose 1 ...` | CMP stored a TCF string denying Purpose 1 | Grant Purpose 1 consent in CMP before calling `FairBid.start()` and restart app. |
| `FairBid not started! You must add the following permissions...` | Missing `INTERNET` or `ACCESS_NETWORK_STATE` | Add both `<uses-permission>` entries to `app/src/main/AndroidManifest.xml`. |
| `RequestFailure.BAD_CREDENTIALS` | Wrong FairBid App ID or placement doesn't belong to App ID | Verify `App ID` and numeric `Placement IDs` in the FairBid Console. |
| `RequestFailure.NO_FILL` | `applicationId` mismatch with console, no active demand, geo/test-mode, or placement paused | Confirm `app/build.gradle` `applicationId` matches the FairBid Console app; open `FairBid.showTestSuite(this)` to inspect placement & network fill status. |
| Native ad shows blank media box or no video fill from AdMob/NextGen | `mediaView` smaller than `120dp × 120dp`, or icon-only creative with visible empty `mediaView` | Ensure `mediaView` is `>= 120dp × 120dp` and collapse when `mediaView.childCount == 0` after `setNativeAd()`. |
| Pangle video shows black screen | Missing `WAKE_LOCK` permission from `<manifest-updates-root>` | Run `resolve_networks.py` and add `<uses-permission android:name="android.permission.WAKE_LOCK" />` inside `<manifest>`. |
