# Native Ads (`NATIVE` Single-Slot & `NATIVE (FEED)` Scrollable List)

Verified against FairBid Android SDK `3.68.1` (`Native`, `NativeAd`, `NativeAdView`, `NativeAdLoadListener`, `NativeAdListener`).

> **CRITICAL API RULE:** `com.fyber.fairbid.ads.Native` has **only** `Native.request(placementId, loadListener)` (plus `impressionDepth`/`notifyLoss`). Never call `Native.show`, `Native.getAdView`, `Native.isAvailable`, `Native.destroy`, or `NativeOptions` — they do not exist.

**Network Support Note:** Native Ads require FairBid SDK `3.68.0+` and `minSdk 23+`. Supported networks: **DT Exchange** (built-in), **Pangle**, **AdMob/Google Bidding**, and **GMA NextGen** (`fairbid-sdk-adapter-nextgen`). Google Ad Manager (GAM) does **not** support Native Ads.

---

## 1. Shared Native Layout & Policy Requirements

Every Native integration (Single-Slot, Scrollable Feed, or Compose `AndroidView`) uses a `<com.fyber.fairbid.ads.nativead.NativeAdView>` layout (`res/layout/native_ad_item.xml`):

1. **Mandatory Ad Disclosure:** Include an explicit visible `"Ad"` or `"Sponsored"` badge.
2. **Mandatory `adChoicesView`:** Include a `FrameLayout` with `android:minWidth="15dp" android:minHeight="15dp"` and bind `adView.adChoicesView`. (Pangle renders AdChoices here; DT Exchange / AdMob / NextGen render inside `mediaView`, leaving it empty, but it **must** always be wired.)
3. **Minimum Sizes:**
   - `mediaView` (`FrameLayout`): at least **`120dp × 120dp`** (e.g., `match_parent` × `180dp`). Below `120dp × 120dp`, AdMob / GMA NextGen will not serve video fills.
   - Interactive/icon sub-views: at least `32dp × 32dp` (`iconView` `44dp × 44dp`, CTA `Button` height `36dp`).

### Reference Layout (`res/layout/native_ad_item.xml`)
```xml
<?xml version="1.0" encoding="utf-8"?>
<com.fyber.fairbid.ads.nativead.NativeAdView xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/native_ad_view"
    android:layout_width="match_parent"
    android:layout_height="wrap_content">

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginHorizontal="16dp"
        android:layout_marginVertical="8dp"
        android:orientation="vertical"
        android:padding="12dp">

        <RelativeLayout
            android:layout_width="match_parent"
            android:layout_height="wrap_content">

            <ImageView
                android:id="@+id/ad_app_icon"
                android:layout_width="44dp"
                android:layout_height="44dp"
                android:layout_alignParentStart="true"
                android:layout_alignParentTop="true"
                android:layout_marginEnd="10dp"
                android:contentDescription="@null"
                android:scaleType="centerCrop" />

            <!-- Mandatory AdChoices container (min 15x15dp) -->
            <FrameLayout
                android:id="@+id/ad_choices"
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:layout_alignParentTop="true"
                android:layout_alignParentEnd="true"
                android:layout_marginStart="8dp"
                android:minWidth="15dp"
                android:minHeight="15dp" />

            <TextView
                android:id="@+id/ad_headline"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_alignParentTop="true"
                android:layout_toStartOf="@id/ad_choices"
                android:layout_toEndOf="@id/ad_app_icon"
                android:ellipsize="end"
                android:maxLines="1"
                android:textSize="15sp"
                android:textStyle="bold" />

            <TextView
                android:id="@+id/ad_badge"
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:layout_below="@id/ad_headline"
                android:layout_marginTop="2dp"
                android:layout_marginEnd="6dp"
                android:layout_toEndOf="@id/ad_app_icon"
                android:paddingHorizontal="4dp"
                android:paddingVertical="1dp"
                android:text="Ad"
                android:textSize="10sp"
                android:textStyle="bold" />

            <TextView
                android:id="@+id/ad_advertiser"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_below="@id/ad_headline"
                android:layout_marginTop="2dp"
                android:layout_toStartOf="@id/ad_choices"
                android:layout_toEndOf="@id/ad_badge"
                android:ellipsize="end"
                android:maxLines="1"
                android:textSize="12sp" />
        </RelativeLayout>

        <TextView
            android:id="@+id/ad_body"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="6dp"
            android:ellipsize="end"
            android:maxLines="2"
            android:textSize="13sp" />

        <!-- Media container (min 120x120dp; collapsed if icon-only creative has no media child) -->
        <FrameLayout
            android:id="@+id/ad_media"
            android:layout_width="match_parent"
            android:layout_height="180dp"
            android:layout_marginTop="8dp" />

        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="8dp"
            android:gravity="center_vertical"
            android:orientation="horizontal">

            <RatingBar
                android:id="@+id/ad_stars"
                style="?android:attr/ratingBarStyleSmall"
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:isIndicator="true"
                android:numStars="5"
                android:stepSize="0.5"
                android:visibility="gone" />

            <TextView
                android:id="@+id/ad_store"
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:layout_marginStart="6dp"
                android:textSize="11sp"
                android:visibility="gone" />

            <TextView
                android:id="@+id/ad_price"
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:layout_marginStart="6dp"
                android:textSize="11sp"
                android:visibility="gone" />

            <View
                android:layout_width="0dp"
                android:layout_height="1dp"
                android:layout_weight="1" />

            <Button
                android:id="@+id/ad_call_to_action"
                android:layout_width="wrap_content"
                android:layout_height="36dp"
                android:minWidth="80dp"
                android:paddingHorizontal="12dp"
                android:textAllCaps="false"
                android:textSize="13sp" />
        </LinearLayout>
    </LinearLayout>
</com.fyber.fairbid.ads.nativead.NativeAdView>
```

### View Wiring, Optional Asset Guards & Icon-Only Media Guard
Always call `adView.setNativeAd(nativeAd)` first, then hide absent optional slots (including collapsing `mediaView` when an icon-only creative attaches zero media child views):

```kotlin
private fun setupNativeAdView(root: View): NativeAdView {
    val adView = root.findViewById<NativeAdView>(R.id.native_ad_view)
    adView.titleView = root.findViewById(R.id.ad_headline)
    adView.bodyView = root.findViewById(R.id.ad_body)
    adView.callToActionView = root.findViewById(R.id.ad_call_to_action)
    adView.iconView = root.findViewById(R.id.ad_app_icon)
    adView.mediaView = root.findViewById(R.id.ad_media)
    adView.adChoicesView = root.findViewById(R.id.ad_choices)
    adView.advertiserView = root.findViewById(R.id.ad_advertiser)
    adView.storeView = root.findViewById(R.id.ad_store)
    adView.priceView = root.findViewById(R.id.ad_price)

    val starRatingBar = root.findViewById<RatingBar>(R.id.ad_stars)
    adView.starRatingViewFactory = NativeAdView.StarRatingViewFactory { rating ->
        starRatingBar.rating = rating.toFloat()
        starRatingBar.visibility = View.VISIBLE
        starRatingBar
    }
    return adView
}

private fun applyOptionalVisibility(adView: NativeAdView) {
    adView.iconView?.let { it.visibility = if (it.drawable == null) View.GONE else View.VISIBLE }
    adView.mediaView?.let { it.visibility = if (it.childCount == 0) View.GONE else View.VISIBLE }
    adView.bodyView?.visibility = if (adView.bodyView?.text.isNullOrBlank()) View.GONE else View.VISIBLE
    adView.callToActionView?.visibility = if (adView.callToActionView?.text.isNullOrBlank()) View.GONE else View.VISIBLE
    adView.advertiserView?.visibility = if (adView.advertiserView?.text.isNullOrBlank()) View.GONE else View.VISIBLE
    adView.storeView?.visibility = if (adView.storeView?.text.isNullOrBlank()) View.GONE else View.VISIBLE
    adView.priceView?.visibility = if (adView.priceView?.text.isNullOrBlank()) View.GONE else View.VISIBLE
}

private fun applyMediaAspectRatio(adView: NativeAdView, nativeAd: NativeAd) {
    val ratio = nativeAd.mediaAspectRatio?.takeIf { it > 0f } ?: return
    val mediaView = adView.mediaView?.takeIf { it.visibility == View.VISIBLE } ?: return
    mediaView.post {
        val w = mediaView.width
        if (w > 0) {
            mediaView.layoutParams = mediaView.layoutParams.apply { height = (w / ratio).toInt() }
        }
    }
}
```

---

## 2. Single-Slot Native (`NATIVE`)

Mandatory rules:
1. **One in-flight request per placement:** Guard with `isRequestInFlight`.
2. **Main thread + lifecycle guard:** Post to `Handler(Looper.getMainLooper())`; if screen is destroyed (`isDestroyed || isFinishing` in Activity, or `view == null || !isAdded` in Fragment), call `nativeAd.destroy()` immediately.
3. **Attach `nativeAd.adListener` BEFORE `adView.setNativeAd(nativeAd)`** so `onShow` is never missed.
4. **Teardown:** Call `nativeAdView?.destroy()` (which destroys the bound `NativeAd`) and `cachedNativeAd?.destroy()` (for any loaded-but-unbound ad) in `onDestroy()` / `onDestroyView()`.

```kotlin
private val mainHandler = Handler(Looper.getMainLooper())
private var nativeAdView: NativeAdView? = null
private var cachedNativeAd: NativeAd? = null
private var isRequestInFlight = false

private fun requestSingleNative(placementId: String, container: FrameLayout) {
    if (isRequestInFlight) return
    isRequestInFlight = true
    cachedNativeAd?.destroy()
    cachedNativeAd = null

    Native.request(placementId, object : NativeAdLoadListener {
        override fun onRequestStart(placementId: String, requestId: String) {
            Log.d("FairBidTTFI", "AD_REQUEST format=NATIVE placement=$placementId req=$requestId")
        }

        override fun onLoad(placementId: String, nativeAd: NativeAd) {
            mainHandler.post {
                isRequestInFlight = false
                if (isDestroyed || isFinishing) {
                    nativeAd.destroy()
                    return@post
                }
                Log.d("FairBidTTFI", "AD_AVAILABLE format=NATIVE placement=$placementId")
                nativeAd.adListener = object : NativeAdListener {
                    override fun onShow(placementId: String, impressionData: ImpressionData) {
                        Log.d(
                            "FairBidTTFI",
                            "FIRST_IMPRESSION format=NATIVE placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}"
                        )
                    }
                    override fun onClick(placementId: String) {
                        Log.d("FairBidTTFI", "AD_CLICK format=NATIVE placement=$placementId")
                    }
                    override fun onError(placementId: String, error: NativeAdError) {
                        Log.w("FairBidTTFI", "AD_ERROR format=NATIVE placement=$placementId failure=${error.failure} msg=${error.errorMessage}")
                    }
                }
                cachedNativeAd?.destroy()
                cachedNativeAd = nativeAd
                renderSingleNative(nativeAd, container)
            }
        }

        override fun onFailedToLoad(placementId: String, error: NativeAdError) {
            mainHandler.post {
                isRequestInFlight = false
                Log.w("FairBidTTFI", "AD_UNAVAILABLE format=NATIVE placement=$placementId failure=${error.failure} msg=${error.errorMessage}")
            }
        }
    })
}

private fun renderSingleNative(nativeAd: NativeAd, container: FrameLayout) {
    container.removeAllViews()
    nativeAdView?.destroy()
    nativeAdView = null

    val adView = setupNativeAdView(layoutInflater.inflate(R.layout.native_ad_item, container, false))
    cachedNativeAd = null
    adView.setNativeAd(nativeAd)
    applyOptionalVisibility(adView)
    container.addView(adView)
    applyMediaAspectRatio(adView, nativeAd)
    nativeAdView = adView
}
```

### Jetpack Compose Single-Slot Native Wrapper
```kotlin
@Composable
fun FairBidNativeAdCard(nativeAd: NativeAd?, modifier: Modifier = Modifier) {
    val ad = nativeAd ?: return
    var boundView by remember { mutableStateOf<NativeAdView?>(null) }

    DisposableEffect(ad) {
        onDispose {
            boundView?.destroy()
            boundView = null
        }
    }

    AndroidView(
        modifier = modifier.fillMaxWidth(),
        factory = { ctx ->
            val root = LayoutInflater.from(ctx).inflate(R.layout.native_ad_item, null, false)
            setupNativeAdView(root).also { adView ->
                adView.setNativeAd(ad)
                applyOptionalVisibility(adView)
                applyMediaAspectRatio(adView, ad)
                boundView = adView
            }
        }
    )
}
```

---

## 3. Scrollable List / Feed Native (`NATIVE (FEED)` / `NATIVE_FEED`)

Follow **all 5 mandatory rules** to prevent impression leaks, RecyclerView jank, and ad-reuse crashes:

1. **One ready ad per placement (`readyAds` + `inFlightPlacements`):**
   - `if (placementId in inFlightPlacements || readyAds.containsKey(placementId)) return`
   - Prime once on screen open (`onViewCreated` / `onCreate`).
   - Set `LinearLayoutManager(context).apply { isItemPrefetchEnabled = false }` so off-screen prefetch does not consume `readyAds` prematurely.
   - Space ad rows with `AD_FREQUENCY = 8` so two rows for the same placement are never visible simultaneously.
2. **Never request inside `onBindViewHolder` or scroll listeners — chain strictly from `NativeAdListener.onShow`:**
   - `takeAdView(placementId)` atomically calls `readyAds.remove(placementId) ?: return null`, sets `nativeAd.adListener` (whose `onShow` logs `FIRST_IMPRESSION` and calls `requestAd(placementId)`), binds `adView.setNativeAd(nativeAd)`, and returns `adView`.
   - When `onLoad` finishes, store `readyAds.put(placementId, nativeAd)?.destroy()` and immediately bind any currently visible waiting `AdSlot` row (`findFirstVisibleItemPosition()..findLastVisibleItemPosition()`).
3. **Collapse unfilled rows cleanly:** Set `itemView.visibility = View.GONE` and `adContainer.removeAllViews()`. Never assign `RecyclerView.LayoutParams(0, 0)` (causes `ItemAnimator` fling glitches).
4. **Exponential backoff on `RequestFailure.NO_FILL` only:** `2s → 4s → 8s → 16s → 32s` max; reset delay map on `onLoad`.
5. **Destroy on recycle & screen teardown:**
   - In `onViewRecycled(holder)`: call `holder.destroyAdView()` (`adContainer.removeAllViews(); adView?.destroy(); adView = null`). Never reuse a recycled `NativeAdView` or `NativeAd`.
   - In `onDestroyView()` / `onDestroy()`:
     ```kotlin
     mainHandler.removeCallbacksAndMessages(null)
     recyclerView?.adapter = null             // Recycles every row and destroys bound views
     readyAds.values.forEach { it.destroy() } // Destroys loaded-but-unbound ads
     readyAds.clear()
     inFlightPlacements.clear()
     retryDelaysMs.clear()
     ```

### Reference Feed Row Layout (`res/layout/item_feed_ad.xml`)
```xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical">

    <TextView
        android:id="@+id/feed_ad_sponsored_label"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:layout_marginHorizontal="16dp"
        android:layout_marginTop="4dp"
        android:text="Sponsored"
        android:textSize="11sp"
        android:textStyle="bold" />

    <FrameLayout
        android:id="@+id/feed_ad_container"
        android:layout_width="match_parent"
        android:layout_height="wrap_content" />
</LinearLayout>
```

### Reference Feed Controller Pattern
```kotlin
companion object {
    private const val AD_FREQUENCY = 8
    private const val INITIAL_RETRY_DELAY_MS = 2_000L
    private const val MAX_RETRY_DELAY_MS = 32_000L
}

private val readyAds = mutableMapOf<String, NativeAd>()
private val inFlightPlacements = mutableSetOf<String>()
private val retryDelaysMs = mutableMapOf<String, Long>()
private val mainHandler = Handler(Looper.getMainLooper())

private fun requestFeedAd(placementId: String) {
    if (placementId in inFlightPlacements || readyAds.containsKey(placementId)) return
    inFlightPlacements.add(placementId)

    Native.request(placementId, object : NativeAdLoadListener {
        override fun onRequestStart(placementId: String, requestId: String) {
            Log.d("FairBidTTFI", "AD_REQUEST format=NATIVE_FEED placement=$placementId req=$requestId")
        }
        override fun onLoad(placementId: String, nativeAd: NativeAd) {
            mainHandler.post {
                inFlightPlacements.remove(placementId)
                if (!isScreenActive()) {
                    nativeAd.destroy()
                    return@post
                }
                Log.d("FairBidTTFI", "AD_AVAILABLE format=NATIVE_FEED placement=$placementId")
                retryDelaysMs.remove(placementId)
                readyAds.put(placementId, nativeAd)?.destroy()
                bindVisibleWaitingRow(placementId)
            }
        }
        override fun onFailedToLoad(placementId: String, error: NativeAdError) {
            mainHandler.post {
                inFlightPlacements.remove(placementId)
                if (!isScreenActive()) return@post
                Log.w("FairBidTTFI", "AD_UNAVAILABLE format=NATIVE_FEED placement=$placementId failure=${error.failure} msg=${error.errorMessage}")
                if (error.failure != RequestFailure.NO_FILL) return@post
                val delayMs = retryDelaysMs[placementId] ?: INITIAL_RETRY_DELAY_MS
                if (delayMs > MAX_RETRY_DELAY_MS) return@post
                retryDelaysMs[placementId] = delayMs * 2
                mainHandler.postDelayed({ if (isScreenActive()) requestFeedAd(placementId) }, delayMs)
            }
        }
    })
}

private fun takeAdView(placementId: String): NativeAdView? {
    val nativeAd = readyAds.remove(placementId) ?: return null
    val adView = setupNativeAdView(layoutInflater.inflate(R.layout.native_ad_item, recyclerView, false))
    nativeAd.adListener = object : NativeAdListener {
        override fun onShow(placementId: String, impressionData: ImpressionData) {
            Log.d(
                "FairBidTTFI",
                "FIRST_IMPRESSION format=NATIVE_FEED placement=$placementId source=${impressionData.demandSource} payout=${impressionData.netPayout} ${impressionData.currency}"
            )
            mainHandler.post {
                if (isScreenActive()) requestFeedAd(placementId)
            }
        }
        override fun onClick(placementId: String) {}
        override fun onError(placementId: String, error: NativeAdError) {}
    }
    adView.setNativeAd(nativeAd)
    applyOptionalVisibility(adView)
    applyMediaAspectRatio(adView, nativeAd)
    return adView
}
```
