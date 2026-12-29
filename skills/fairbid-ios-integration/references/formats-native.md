# Native Ads on iOS (`NATIVE` Single-Slot & `NATIVE (FEED)` Scrollable List)

Verified directly against compiled FairBid iOS SDK `3.68.1` public headers (`FYBNative.h`, `FYBNativeOptions.h`, `FYBNativeAd.h`, `FYBNativeAdView.h`, `FYBNativeAdLoadDelegate.h`, `FYBNativeAdDelegate.h`).

> **CRITICAL API RULE (Avoid Legacy/Hallucinated Patterns):**
> - `FYBNativeAdView` is a **concrete `UIView` subclass** (NOT a protocol).
> - `FYBNative` has **only** `FYBNative.request(_:delegate:)` / `FYBNative.request(_:delegate:options:)` and `FYBNative.impressionDepth`.
> - `FYBNative.delegate`, `FYBNative.destroy(_:)`, `nativeAd.bind(to:)`, and `nativeAd.callToActionText` **do not exist** (use `nativeAd.callToAction`, `nativeAd.delegate = self`, `adView.setNativeAd(nativeAd)`, and `adView.destroy()`).
> - `FYBNativeAdLoadDelegate` uses explicit `NS_SWIFT_NAME`, so `nativeAdDidFailToLoad(_:withError:)` is **NOT** split in Swift.

---

## 1. Layout & Policy Requirements (`FYBNativeAdView`)

1. **Mandatory Disclosure:** Visible `"Ad"` or `"Sponsored"` label inside `FYBNativeAdView`.
2. **Mandatory `adChoicesView`:** Assign `adView.adChoicesView` (min `15×15 pt`).
3. **Minimum `mediaView` Size:** At least **`120×120 pt`** (e.g., full width × `180 pt`). AdMob rejects video fills below `120×120 pt`.
4. **Deferred Layout Pass for AdMob:** After `adView.setNativeAd(nativeAd)`, call `DispatchQueue.main.async { adView.setNeedsLayout(); adView.layoutIfNeeded() }` so mediated AdMob media views compute their final frame cleanly.
5. **Icon-Only Creative Guard:** After `setNativeAd(nativeAd)`, collapse `mediaView` (`isHidden = true` / height `0`) if `mediaView.subviews.isEmpty`.

---

## 2. Single-Slot Native (`NATIVE`) — UIKit & Swift

```swift
import FairBidSDK
import UIKit
import os

final class NativeAdController: NSObject, FYBNativeAdLoadDelegate, FYBNativeAdDelegate {
    private let ttfiLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")
    private let placementId: String
    private weak var containerView: UIView?
    private weak var presentingVC: UIViewController?
    private var currentAdView: FYBNativeAdView?
    private var isRequestInFlight = false

    init(placementId: String, containerView: UIView, presentingVC: UIViewController) {
        self.placementId = placementId
        self.containerView = containerView
        self.presentingVC = presentingVC
        super.init()
    }

    func requestAd() {
        guard !isRequestInFlight else { return }
        isRequestInFlight = true
        let opts = FYBNativeOptions(presentingViewController: presentingVC, customParameters: [:])
        FYBNative.request(placementId, delegate: self, options: opts)
    }

    func teardown() {
        currentAdView?.destroy()
        currentAdView?.removeFromSuperview()
        currentAdView = nil
    }

    // MARK: - FYBNativeAdLoadDelegate (both methods required)
    func nativeAdDidRequestStart(_ placementId: String, requestId: String) {
        os_log("AD_REQUEST format=NATIVE placement=%{public}@ req=%{public}@", log: ttfiLog, type: .info, placementId, requestId)
    }

    func nativeAdDidLoad(_ placementId: String, nativeAd: FYBNativeAd) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let container = self.containerView else { return }
            self.isRequestInFlight = false
            os_log("AD_AVAILABLE format=NATIVE placement=%{public}@", log: ttfiLog, type: .info, placementId)

            // Attach FYBNativeAdDelegate BEFORE setNativeAd so nativeAdDidShow is never missed
            nativeAd.delegate = self

            self.teardown()
            let adView = Self.buildNativeAdView()
            adView.setNativeAd(nativeAd)
            adView.mediaView?.isHidden = (adView.mediaView?.subviews.isEmpty ?? true)
            adView.bodyLabel?.isHidden = (nativeAd.body?.isEmpty ?? true)
            adView.advertiserLabel?.isHidden = (nativeAd.advertiser?.isEmpty ?? true)
            adView.callToActionView?.isHidden = (nativeAd.callToAction?.isEmpty ?? true)

            adView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(adView)
            NSLayoutConstraint.activate([
                adView.topAnchor.constraint(equalTo: container.topAnchor),
                adView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                adView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                adView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
            DispatchQueue.main.async {
                adView.setNeedsLayout()
                adView.layoutIfNeeded()
            }
            self.currentAdView = adView
        }
    }

    func nativeAdDidFailToLoad(_ placementId: String, withError error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.isRequestInFlight = false
            os_log("AD_UNAVAILABLE format=NATIVE placement=%{public}@ msg=%{public}@", log: self?.ttfiLog ?? .default, type: .default, placementId, error.localizedDescription)
        }
    }

    // MARK: - FYBNativeAdDelegate
    func nativeAdDidShow(_ placementId: String, impressionData: FYBImpressionData) {
        os_log(
            "FIRST_IMPRESSION format=NATIVE placement=%{public}@ source=%{public}@ payout=%{public}@ %{public}@",
            log: ttfiLog, type: .info,
            placementId,
            impressionData.demandSource ?? "unknown",
            impressionData.netPayout?.stringValue ?? "0",
            impressionData.currency ?? "USD"
        )
    }

    func nativeAdDidClick(_ placementId: String) {
        os_log("AD_CLICK format=NATIVE placement=%{public}@", log: ttfiLog, type: .info, placementId)
    }

    func nativeAdDidError(_ placementId: String, withError error: Error) {
        os_log("AD_ERROR format=NATIVE placement=%{public}@ msg=%{public}@", log: ttfiLog, type: .default, placementId, error.localizedDescription)
    }

    static func buildNativeAdView() -> FYBNativeAdView {
        let adView = FYBNativeAdView()
        let icon = UIImageView()
        let title = UILabel(); title.font = .boldSystemFont(ofSize: 15)
        let badge = UILabel(); badge.text = "Ad"; badge.font = .boldSystemFont(ofSize: 10)
        let advertiser = UILabel(); advertiser.font = .systemFont(ofSize: 12)
        let adChoices = UIView()
        let body = UILabel(); body.font = .systemFont(ofSize: 13); body.numberOfLines = 2
        let media = UIView()
        let cta = UIButton(type: .system)

        // Wire outlets on concrete FYBNativeAdView
        adView.iconView = icon
        adView.titleLabel = title
        adView.advertiserLabel = advertiser
        adView.adChoicesView = adChoices
        adView.bodyLabel = body
        adView.mediaView = media
        adView.callToActionView = cta

        // Assemble Auto Layout stack (media >= 120x120pt, adChoices >= 15x15pt)
        [icon, title, badge, advertiser, adChoices, body, media, cta].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        let headerRight = UIStackView(arrangedSubviews: [title, UIStackView(arrangedSubviews: [badge, advertiser])])
        headerRight.axis = .vertical; headerRight.spacing = 2
        let header = UIStackView(arrangedSubviews: [icon, headerRight, adChoices])
        header.axis = .horizontal; header.alignment = .top; header.spacing = 8
        let rootStack = UIStackView(arrangedSubviews: [header, body, media, cta])
        rootStack.axis = .vertical; rootStack.spacing = 8
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        adView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
            adChoices.widthAnchor.constraint(greaterThanOrEqualToConstant: 15),
            adChoices.heightAnchor.constraint(greaterThanOrEqualToConstant: 15),
            media.heightAnchor.constraint(equalToConstant: 180),
            cta.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            rootStack.topAnchor.constraint(equalTo: adView.topAnchor, constant: 12),
            rootStack.bottomAnchor.constraint(equalTo: adView.bottomAnchor, constant: -12),
            rootStack.leadingAnchor.constraint(equalTo: adView.leadingAnchor, constant: 12),
            rootStack.trailingAnchor.constraint(equalTo: adView.trailingAnchor, constant: -12),
        ])
        return adView
    }
}
```

---

## 3. SwiftUI Wrapper (`UIViewRepresentable`)

```swift
import FairBidSDK
import SwiftUI

struct FairBidNativeAdCard: UIViewRepresentable {
    let nativeAd: FYBNativeAd

    final class Coordinator {
        weak var adView: FYBNativeAdView?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FYBNativeAdView {
        let adView = NativeAdController.buildNativeAdView()
        adView.setNativeAd(nativeAd)
        DispatchQueue.main.async {
            adView.setNeedsLayout()
            adView.layoutIfNeeded()
        }
        context.coordinator.adView = adView
        return adView
    }

    func updateUIView(_ uiView: FYBNativeAdView, context: Context) {}

    static func dismantleUIView(_ uiView: FYBNativeAdView, coordinator: Coordinator) {
        coordinator.adView?.destroy()
        coordinator.adView = nil
    }
}
```

---

## 4. Scrollable Feed (`NATIVE (FEED)` in `UITableView` / `UICollectionView`)

Follow the exact same 5 feed lifecycle rules as Android:
1. Keep **at most one ready `FYBNativeAd` per placement** (`readyAds[placementId]`) and one in-flight request (`inFlightPlacements`).
2. Space ad rows (`adFrequency = 8`) so two slots for the same placement are never visible together.
3. **Never request inside `cellForRowAt` or `scrollViewDidScroll`** — trigger the next `FYBNative.request(...)` strictly inside `nativeAdDidShow(_:impressionData:)`.
4. **Destroy on reuse (`prepareForReuse()` / `didEndDisplaying`):** call `adView?.destroy(); adView?.removeFromSuperview(); adView = nil`. Never reuse a `FYBNativeAdView` or `FYBNativeAd` across cells.
5. **Teardown (`deinit` / `viewDidDisappear` permanently):** destroy all bound cell ad views and clear `readyAds`.
