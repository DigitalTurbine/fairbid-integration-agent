# Standard Ad Formats: Banner, MREC, Interstitial & Rewarded

Verified against FairBid Android SDK `3.68.1` public APIs (`Banner`, `BannerOptions`, `BannerSize`, `Interstitial`, `Rewarded`).

Every snippet wires structured `FairBidTTFI` logs so `verify_ttfi.sh --adb` can confirm **First Impression (`onShow`)** automatically.

---

## 1. Banner (`BANNER`) & MREC (`MREC`)

### Key API Facts
- `Banner.show(placementId, options, activity)` shows both standard banners (`BannerSize.SMART` — 320×50 phone / 728×90 tablet) and MRECs (`BannerSize.MREC` — 300×250).
- Placement modes:
  - **Screen edge (zero layout XML needed — fastest TTFI):** `BannerOptions().placeAtTheBottom().withSize(BannerSize.SMART)` or `.placeAtTheTop()`.
  - **Explicit container (recommended for MREC, custom layouts, & Compose):** `BannerOptions().placeInContainer(containerViewGroup).withSize(BannerSize.SMART)` (or `BannerSize.MREC`).
  - Optional adaptive sizing: `.setAdaptive(true)`.
- Always call `Banner.destroy(placementId)` in `onDestroy()` / `onDestroyView()` / Compose `onDispose` to prevent leaks.
- Calling `Banner.hide(placementId)` hides the banner without destroying it; a later `Banner.show(...)` re-shows it.

### Kotlin (XML Views / Activity)
```kotlin
import android.util.Log
import android.view.ViewGroup
import com.fyber.fairbid.ads.Banner
import com.fyber.fairbid.ads.ImpressionData
import com.fyber.fairbid.ads.banner.BannerError
import com.fyber.fairbid.ads.banner.BannerListener
import com.fyber.fairbid.ads.banner.BannerOptions
import com.fyber.fairbid.ads.banner.BannerSize

private fun setupBannerListener() {
    Banner.setBannerListener(object : BannerListener {
        override fun onRequestStart(placementId: String, requestId: String) {
            Log.d("FairBidTTFI", "AD_REQUEST format=BANNER placement=$placementId req=$requestId")
        }
        override fun onLoad(placementId: String) {
            Log.d("FairBidTTFI", "AD_AVAILABLE format=BANNER placement=$placementId")
        }
        override fun onShow(placementId: String, impressionData: ImpressionData) {
            Log.d(
                "FairBidTTFI",
                "FIRST_IMPRESSION format=BANNER placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}"
            )
        }
        override fun onClick(placementId: String) {
            Log.d("FairBidTTFI", "AD_CLICK format=BANNER placement=$placementId")
        }
        override fun onError(placementId: String, error: BannerError) {
            Log.w("FairBidTTFI", "AD_ERROR format=BANNER placement=$placementId failure=${error.failure} msg=${error.errorMessage}")
        }
    })
}

// Edge banner (fastest TTFI — no XML required):
private fun showBottomBanner(placementId: String) {
    val options = BannerOptions()
        .placeAtTheBottom()
        .withSize(BannerSize.SMART)
    Banner.show(placementId, options, this)
}

// Container Banner or MREC (container must be >= 300dp x 250dp for MREC):
private fun showMrecInContainer(placementId: String, container: ViewGroup) {
    val options = BannerOptions()
        .placeInContainer(container)
        .withSize(BannerSize.MREC)
    Banner.show(placementId, options, this)
}

override fun onDestroy() {
    Banner.destroy(BANNER_PLACEMENT_ID)
    super.onDestroy()
}
```

### Jetpack Compose Wrapper (`BANNER` and `MREC`)
When `preflight.sh` reports `jetpack-compose` or `hybrid-compose-xml`, wrap `BannerOptions().placeInContainer(frameLayout)` inside `AndroidView` and clean up with `DisposableEffect`:

```kotlin
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.widget.FrameLayout
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.fyber.fairbid.ads.Banner
import com.fyber.fairbid.ads.banner.BannerOptions
import com.fyber.fairbid.ads.banner.BannerSize

tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

@Composable
fun FairBidBannerAd(
    placementId: String,
    bannerSize: BannerSize = BannerSize.SMART,
    modifier: Modifier = Modifier
) {
    val activity = LocalContext.current.findActivity() ?: return
    val sizeModifier = when (bannerSize) {
        BannerSize.MREC -> modifier.width(300.dp).height(250.dp)
        BannerSize.SMART -> modifier.fillMaxWidth().height(50.dp)
    }

    DisposableEffect(placementId) {
        onDispose { Banner.destroy(placementId) }
    }

    AndroidView(
        modifier = sizeModifier,
        factory = { ctx ->
            FrameLayout(ctx).also { container ->
                val options = BannerOptions()
                    .placeInContainer(container)
                    .withSize(bannerSize)
                Banner.show(placementId, options, activity)
            }
        }
    )
}
```

---

## 2. Interstitial (`INTERSTITIAL`)

### Key API Facts
- **Auto-requesting:** By default, FairBid automatically requests the next interstitial after `onHide` (unless `FairBid.configureForAppId(...).disableAutoRequesting()` or `Interstitial.disableAutoRequesting(id)` was called). Call `Interstitial.request(placementId)` once after `FairBid.start(this)` to prime the first fill; only re-request in `onHide` if you explicitly disabled auto-requesting (calling `request` when auto-requesting is on is harmless but redundant).
- Always check `Interstitial.isAvailable(placementId)` before `Interstitial.show(placementId, activity)`.

### Kotlin
```kotlin
import android.util.Log
import com.fyber.fairbid.ads.ImpressionData
import com.fyber.fairbid.ads.Interstitial
import com.fyber.fairbid.ads.interstitial.InterstitialListener

private fun setupInterstitial(placementId: String) {
    Interstitial.setInterstitialListener(object : InterstitialListener {
        override fun onRequestStart(placementId: String, requestId: String) {
            Log.d("FairBidTTFI", "AD_REQUEST format=INTERSTITIAL placement=$placementId req=$requestId")
        }
        override fun onAvailable(placementId: String) {
            Log.d("FairBidTTFI", "AD_AVAILABLE format=INTERSTITIAL placement=$placementId")
        }
        override fun onUnavailable(placementId: String) {
            Log.w("FairBidTTFI", "AD_UNAVAILABLE format=INTERSTITIAL placement=$placementId")
        }
        override fun onShow(placementId: String, impressionData: ImpressionData) {
            Log.d(
                "FairBidTTFI",
                "FIRST_IMPRESSION format=INTERSTITIAL placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}"
            )
        }
        override fun onClick(placementId: String) {
            Log.d("FairBidTTFI", "AD_CLICK format=INTERSTITIAL placement=$placementId")
        }
        override fun onHide(placementId: String) {
            Log.d("FairBidTTFI", "AD_HIDE format=INTERSTITIAL placement=$placementId")
        }
        override fun onShowFailure(placementId: String, impressionData: ImpressionData) {
            Log.w("FairBidTTFI", "AD_SHOW_FAILURE format=INTERSTITIAL placement=$placementId")
        }
    })
    Interstitial.request(placementId)
}

private fun showInterstitialIfReady(placementId: String) {
    if (Interstitial.isAvailable(placementId)) {
        Interstitial.show(placementId, this)
    } else {
        Interstitial.request(placementId)
    }
}
```

---

## 3. Rewarded (`REWARDED`)

### Key API Facts
- Always wire a **visible user-initiated CTA** (e.g., "Watch Ad to Continue" / "Watch Ad for Reward") at a natural moment (game over, level fail, shop, or dedicated action button if none exists).
- Grant the reward **only** inside `onCompletion(placementId, userRewarded)` when `userRewarded == true`. If the app lacks reward/continue logic, add an explicit `// TODO: Grant in-app reward / resume gameplay here` comment and visible feedback (e.g., Toast or Snackbar).

### Kotlin
```kotlin
import android.util.Log
import com.fyber.fairbid.ads.ImpressionData
import com.fyber.fairbid.ads.Rewarded
import com.fyber.fairbid.ads.rewarded.RewardedListener

private fun setupRewarded(placementId: String) {
    Rewarded.setRewardedListener(object : RewardedListener {
        override fun onRequestStart(placementId: String, requestId: String) {
            Log.d("FairBidTTFI", "AD_REQUEST format=REWARDED placement=$placementId req=$requestId")
        }
        override fun onAvailable(placementId: String) {
            Log.d("FairBidTTFI", "AD_AVAILABLE format=REWARDED placement=$placementId")
            runOnUiThread { updateRewardedButtonState(ready = true) }
        }
        override fun onUnavailable(placementId: String) {
            Log.w("FairBidTTFI", "AD_UNAVAILABLE format=REWARDED placement=$placementId")
            runOnUiThread { updateRewardedButtonState(ready = false) }
        }
        override fun onShow(placementId: String, impressionData: ImpressionData) {
            Log.d(
                "FairBidTTFI",
                "FIRST_IMPRESSION format=REWARDED placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}"
            )
        }
        override fun onClick(placementId: String) {
            Log.d("FairBidTTFI", "AD_CLICK format=REWARDED placement=$placementId")
        }
        override fun onHide(placementId: String) {
            Log.d("FairBidTTFI", "AD_HIDE format=REWARDED placement=$placementId")
        }
        override fun onShowFailure(placementId: String, impressionData: ImpressionData) {
            Log.w("FairBidTTFI", "AD_SHOW_FAILURE format=REWARDED placement=$placementId")
        }
        override fun onCompletion(placementId: String, userRewarded: Boolean) {
            Log.d("FairBidTTFI", "AD_COMPLETION format=REWARDED placement=$placementId userRewarded=$userRewarded")
            if (userRewarded) {
                runOnUiThread {
                    // TODO: Grant publisher-specific reward or continue gameplay here.
                }
            }
        }
    })
    Rewarded.request(placementId)
}

private fun showRewardedIfReady(placementId: String) {
    if (Rewarded.isAvailable(placementId)) {
        Rewarded.show(placementId, this)
    } else {
        Rewarded.request(placementId)
    }
}
```

---

## 4. Java Equivalents (When `primary_language == "java"`)

All FairBid Kotlin objects expose `@JvmStatic` methods, so Java callers use identical static calls:
```java
FairBid.configureForAppId(FAIRBID_APP_ID)
    .withFairBidListener(fairBidListener)
    .enableLogs()
    .start(this);

Banner.setBannerListener(bannerListener);
Banner.show(BANNER_PLACEMENT_ID, new BannerOptions().placeAtTheBottom().withSize(BannerSize.SMART), this);

Interstitial.setInterstitialListener(interstitialListener);
Interstitial.request(INTERSTITIAL_PLACEMENT_ID);
if (Interstitial.isAvailable(INTERSTITIAL_PLACEMENT_ID)) {
    Interstitial.show(INTERSTITIAL_PLACEMENT_ID, this);
}

Rewarded.setRewardedListener(rewardedListener);
Rewarded.request(REWARDED_PLACEMENT_ID);
if (Rewarded.isAvailable(REWARDED_PLACEMENT_ID)) {
    Rewarded.show(REWARDED_PLACEMENT_ID, this);
}
```
