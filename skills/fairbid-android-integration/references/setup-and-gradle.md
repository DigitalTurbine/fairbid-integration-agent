# FairBid Setup, Gradle, Manifest, ProGuard & Existing Mediation Rules

Use this reference during **Stage 1**. Every rule here is verified against FairBid Android SDK `3.68.1` and real-world Android integration tests.

---

## 1. FairBid SDK Dependency: Plugin (Preferred) vs Direct Dependency

### Option A — FairBid Gradle Plugin (Recommended for fastest TTFI & Test Suite)

The FairBid Gradle plugin automatically adds `com.fyber:fairbid-sdk:3.68.1`, generates `com.fyber.fairbid.InjectionStatus` (removing the runtime `"You are missing the FairBid SDK Plugin"` warning), and enables accurate adapter status checks in `FairBid.showTestSuite(activity)`.

**Kotlin DSL (`settings.gradle.kts` + `app/build.gradle.kts`):**
```kotlin
// settings.gradle.kts
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id("com.fyber.fairbid-sdk-plugin") version "3.68.1"
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

// app/build.gradle.kts
plugins {
    id("com.fyber.fairbid-sdk-plugin")
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
```

**Groovy DSL (`settings.gradle` + `app/build.gradle`):**
```groovy
// settings.gradle
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id 'com.fyber.fairbid-sdk-plugin' version '3.68.1'
    }
}

// app/build.gradle
plugins {
    id 'com.fyber.fairbid-sdk-plugin'
    id 'com.android.application'
    id 'kotlin-android'
}
```

### Option B — Direct Dependency (Fallback)

Use if the project cannot apply the Gradle plugin (e.g., restricted plugin portal or custom build logic):

- **Kotlin DSL (`app/build.gradle.kts`):** `implementation("com.fyber:fairbid-sdk:3.68.1")`
- **Groovy (`app/build.gradle`):** `implementation 'com.fyber:fairbid-sdk:3.68.1'`
- **Version Catalog (`gradle/libs.versions.toml`):**
  ```toml
  [versions]
  fairbid = "3.68.1"

  [libraries]
  fairbid-sdk = { group = "com.fyber", name = "fairbid-sdk", version.ref = "fairbid" }
  ```
  And in `app/build.gradle.kts`: `implementation(libs.fairbid.sdk)`

*(If integrating `NATIVE (FEED)`, ensure `androidx.recyclerview:recyclerview:1.3.2` is present.)*

---

## 2. Build Compatibility & Legacy Gradle Modernization

FairBid SDK `3.68.1` is compiled with **Kotlin `2.1.0`**. Check `preflight.sh` output and apply in **one atomic edit**:

| Requirement | Minimum / Target | Action |
|-------------|------------------|--------|
| **Kotlin plugin** | **`2.1.0`+** | Upgrade directly to `2.1.0` in root `build.gradle(.kts)` / `settings.gradle(.kts)` / `libs.versions.toml`. Never step through intermediate `1.9.x` or `2.0.x`. |
| **`minSdk`** | **`23`+** | Required for Native Ads and modern TPNs (AdMob 25.0.0, Pangle 8.4, AppLovin 13.6). If an app must stay below a TPN's `minSdk`, use `<uses-sdk tools:overrideLibrary="..." />` in `AndroidManifest.xml` — FairBid automatically skips starting networks unsupported on older OS devices. |
| **`compileSdk`** | **`35` or `36`** | Required by modern AndroidX & Google Play Services Ads `25.0.0`. |
| **Java / JVM target** | **Java 11+** | Set `sourceCompatibility = JavaVersion.VERSION_11`, `targetCompatibility = JavaVersion.VERSION_11`, `jvmTarget = "11"`. |
| **Repositories** | `mavenCentral()` + `google()` | Replace deprecated `jcenter()`. |
| **Legacy AGP (`4.x`–`7.x`)** | AGP `8.4.1` + Gradle `8.7` | Update `com.android.tools.build:gradle:8.4.1`, `gradle-8.7-bin.zip`, move `package` from `AndroidManifest.xml` to `namespace` in `app/build.gradle`, enable `buildFeatures { buildConfig = true }` (needed for `BuildConfig.DEBUG` on AGP 8+), remove `kotlin-android-extensions`, add `android:exported="true"` on activities with `<intent-filter>`. |
| **Jetpack Compose + Kotlin `2.1.0`** | `org.jetbrains.kotlin.plugin.compose` `2.1.0` | When upgrading a Compose app from Kotlin `< 2.0`, apply `id("org.jetbrains.kotlin.plugin.compose") version "2.1.0"`, remove deprecated `composeOptions { kotlinCompilerExtensionVersion ... }` and `kotlinOptions { useIR = true }`, bump Compose UI/Material to `1.7.x` (replace deprecated `rememberRipple()` with `androidx.compose.material.ripple()`). |
| **Gradle JVM heap (`gradle.properties`)** | **`-Xmx2048m` (`-Xmx4096m` for 2+ TPNs)** | Ensure an **uncommented** `org.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8` exists in root `gradle.properties` to prevent `OutOfMemoryError: Java heap space` during `:dexBuilderDebug` with FairBid plugin + multiple TPNs (AdMob, Pangle, etc.). |
| **AGP `9.x` / Gradle `9.x`** | SDK `3.68.1` compiles & fills (`--no-configuration-cache`) | `com.fyber.fairbid-sdk-plugin:3.68.1` resolves `fairbid-sdk` and serves ads cleanly on AGP 9.x / Gradle 9.x, but: (1) if `org.gradle.configuration-cache=true` is set in `gradle.properties`, pass `--no-configuration-cache` (or set `org.gradle.configuration-cache=false` / use direct `com.fyber:fairbid-sdk:3.68.1`) so eager plugin configuration resolution does not stall; (2) AGP 9's legacy variant-API removal skips `:debugInjectClasses` (Test Suite shows a plugin warning while mediation & impressions work normally). |
| **MultiDex (if `minSdk < 21` or many TPNs)** | `multiDexEnabled = true` | Enable if integrating 4+ mediation networks. |

---

## 3. Existing Mediation & Duplicate AAR Decision Matrix (Critical!)

Real-world migrations proved that blindly adding FairBid on top of an existing AppLovin MAX / Fyber adapter / local AAR stack causes **duplicate classes** followed by **runtime startup failures** that disable the SDK.

Handle `preflight.sh` findings strictly by case:

### Case A — Clean App (No Existing Ad SDK)
Proceed directly with Option A (FairBid plugin) + Stage 1 Build Gate. Fastest TTFI path.

### Case B — Duplicate Local Fyber / OM SDK AARs (`fyber-marketplace-*.aar`, `omsdk-*.aar`)
FairBid `3.68.1` already bundles DT Exchange (`marketplace-sdk:8.5.1`) and OM SDK.
- **DO:** Delete or remove the local `fyber-marketplace-*.aar` and `omsdk-*.aar` dependencies from `app/build.gradle(.kts)` and `app/libs/`.
- **DO NOT:** Add global `configurations.all { exclude(group = "com.fyber", module = "marketplace-sdk") }` or exclude `om-sdk`. Trimming those modules corrupts `InjectionStatus` generation and crashes FairBid at runtime.

### Case C — Existing Competing Mediation (AppLovin MAX, IronSource/LevelPlay, CloudX)
1. **Default for fastest TTFI (Clean Migration):** Unless the user explicitly asked to keep the existing mediation as a fallback, **remove the competing mediation's ad calls and Fyber adapters** (e.g., `com.applovin.mediation:fyber-adapter`, `MaxAdView`, `MaxInterstitialAd`, `MaxRewardedAd`, `strings_max.xml`), keep the app's existing ad trigger points (e.g., WebView JS bridge or game-over hooks), and wire FairBid cleanly into those hooks.
   - *Note:* If AppLovin or IronSource is listed in the user's `## Networks`, keep/replace ONLY the TPN SDK version from `resolve_networks.py` (`adapters_list.xml`) so FairBid mediates it cleanly — do **not** run MAX's own mediation init alongside FairBid.
2. **Explicit Dual-Stack Fallback (Only when user explicitly asks to keep existing SDK as fallback):**
   - Still remove duplicate local `fyber-marketplace`/`omsdk` AARs and `com.applovin.mediation:fyber-adapter`.
   - Initialize FairBid **first**, then the fallback SDK.
   - Request/show FairBid primary; trigger fallback **only** inside FairBid failure callbacks:
     - Banner: `BannerListener.onError(placementId, error)` → show fallback banner.
     - Interstitial: `InterstitialListener.onUnavailable(placementId)` → load fallback; on show, prefer `Interstitial.isAvailable(id)` else fallback.
     - Rewarded: `RewardedListener.onUnavailable(placementId)` → load fallback; grant reward in both FairBid `onCompletion` and fallback reward callback.
     - Native: `NativeAdLoadListener.onFailedToLoad(placementId, error)` → trigger fallback native loader.
   - Never load both SDKs for the same slot simultaneously.

---

## 4. AndroidManifest.xml & Merger Conflict Resolution

1. **Always add** `xmlns:tools="http://schemas.android.com/tools"` on `<manifest>`.
2. **Always verify** required permissions inside `<manifest>`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET" />
   <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
   ```
3. **Apply both** `<manifest-updates-root>` (direct children of `<manifest>`) and `<manifest-updates-application>` (children of `<application>`) returned by `resolve_networks.py`.
4. **If Gradle fails with `Manifest merger failed`:**
   - Read the exact attribute/element reported in the Gradle log (commonly `android:label`, `android:icon`, `android:allowBackup`, or `android:adServicesConfig`).
   - Add only the minimal targeted override (e.g., `tools:replace="android:label"` or `tools:replace="android:resource"` on the specific `<property>`/`<application>` element) and immediately re-run `./gradlew :<module>:assembleDebug`.

---

## 5. ProGuard / R8 Rules (`app/proguard-rules.pro`)

Add keep rules so release/minified builds never strip FairBid reflection or callbacks:

```proguard
# FairBid SDK
-keep class com.fyber.** { *; }
-dontwarn com.fyber.**
```
