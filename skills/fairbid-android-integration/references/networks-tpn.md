# Mediation Networks (TPN Dependencies via Public `adapters_list.xml`)

Use this reference when the user's prompt contains a `## Networks` section (e.g., `DT Exchange`, `AdMob`, `Pangle`, `AppLovin`, `IronSource`, `Verve`, `Meta`, `InMobi`, `Mintegral`, `Liftoff`, `UnityAds`, `Chartboost`, `Ogury`).

---

## Rule: FairBid-Supported Versions Only (Public Source)

The core `com.fyber:fairbid-sdk` already contains FairBid's adapter code for supported networks. Publishers only add each third-party network (TPN) SDK at the **exact version Digital Turbine publishes as supported** for the FairBid SDK version being integrated.

- **NEVER** pull the latest version from Maven Central or the network's own docs (version mismatch breaks adapter reflection and fails in Test Suite).
- **ALWAYS** use the public FairBid adapters list XML:
  - Canonical public catalog: `https://storage.googleapis.com/gcs-fairbid-sdk-assets-prod-useast1/fairbid-sdk/adapters_list.xml`

---

## Deterministic Resolution (Preferred — Zero Syntax Errors)

Run the bundled resolver script with the project's detected DSL (`kts`, `groovy`, or `toml` from `preflight.sh`):

```bash
python3 <skill-dir>/scripts/resolve_networks.py \
  --networks "DT Exchange,AdMob,Pangle,AppLovin,Verve" \
  --sdk 3.68.1 \
  --dsl kts
```

Apply **all four** sections emitted by the script:
1. **Maven Repositories** → `settings.gradle(.kts)` `dependencyResolutionManagement.repositories` (or root `build.gradle` `allprojects.repositories`). Needed for Pangle, IronSource, Mintegral, Ogury, Chartboost, Verve.
2. **Maven Dependencies** → `app/build.gradle(.kts)` (or `gradle/libs.versions.toml`).
3. **AndroidManifest Root Updates (`<manifest-updates-root>`)** → direct children of `<manifest>` (outside `<application>`). Critical for **Pangle** (`WAKE_LOCK` — prevents black video screens), **Chartboost**, and **Verve**.
4. **AndroidManifest Application Updates (`<manifest-updates-application>`)** → children of `<application>`.

---

## AdMob / Google Ad Manager Crash-Safe TTFI Rule

AdMob (`play-services-ads`) **crashes immediately on app launch** (`IllegalStateException: Invalid application ID`) if `com.google.android.gms.ads.APPLICATION_ID` is missing or left as the literal placeholder `ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy`.

- If the publisher gave their real AdMob App ID → insert it.
- If they did **not** provide one yet → use Google's official crash-safe sample App ID `ca-app-pub-3940256099942544~3347511713` (which `resolve_networks.py` inserts automatically by default) with a clear `TODO` comment and final reminder. This lets the publisher reach **First Impression** immediately via DT Exchange / Test Suite without crashing at startup.

---

## Native Ads Network Matrix (FairBid `3.68.0+`)

| Network | Native Support | Extra Dependency Needed? |
|---------|----------------|--------------------------|
| **DT Exchange** | Yes | None (built into `fairbid-sdk`) |
| **AdMob / Google Bidding** | Yes | `com.google.android.gms:play-services-ads:<xml-ver>` + `APPLICATION_ID` meta-data |
| **Pangle** | Yes | `com.pangle.global:pag-sdk:<xml-ver>` + ByteDance Maven repo + `WAKE_LOCK` |
| **GMA NextGen** | Yes | `com.fyber:fairbid-sdk-adapter-nextgen` + GMA NextGen SDK |
| **Google Ad Manager (GAM)** | **No** | Banner/Interstitial/Rewarded only |
