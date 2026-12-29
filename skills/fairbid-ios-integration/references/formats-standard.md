# Standard iOS Ad Formats (Banner, MREC, Interstitial, Rewarded)

All Swift and Objective-C signatures below are verified against FairBid iOS SDK `3.68.1` public headers (`FYBBanner.h`, `FYBBannerDelegate.h`, `FYBInterstitial.h`, `FYBRewarded.h`).

> **CRITICAL SWIFT BRIDGING TRAPS (Compile Silently & NEVER Fire if Misnamed!):**
> - Banner failure: `func bannerDidFail(toLoad placementId: String, withError error: Error)` *(NOT `bannerDidFailToLoad`!)*
> - Interstitial failure: `func interstitialDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)` *(NOT `interstitialDidFailToShow`!)*
> - Rewarded failure: `func rewardedDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)` *(NOT `rewardedDidFailToShow`!)*
> - Banner show: `FYBBanner.show(in: containerView, options: options)` *(NOT `showBanner(in:options:)`!)*
> - Uppercase enum cases: `FYBBannerSize.MREC`, `FYBMediatedNetwork.GAM`

---

## 1. Banner & MREC (`BANNER` / `MREC`)

### UIKit (Swift)
```swift
import FairBidSDK
import UIKit
import os

final class BannerController: NSObject, FYBBannerDelegate {
    private let ttfiLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")
    private let placementId: String

    init(placementId: String) {
        self.placementId = placementId
        super.init()
        FYBBanner.delegate = self
    }

    func showBanner(in container: UIView, presentingVC: UIViewController? = nil, isMREC: Bool = false) {
        let options = FYBBannerOptions(placementId: placementId)
        options.presentingViewController = presentingVC
        options.position = .bottom
        if isMREC {
            options.size = .MREC // 300x250 — uppercase .MREC in Swift
        } else {
            options.size = .smart
        }
        FYBBanner.show(in: container, options: options)
    }

    func destroy() {
        FYBBanner.destroy(placementId)
    }

    // MARK: - FYBBannerDelegate
    func bannerWillRequest(_ placementId: String, withRequestId requestId: String) {
        os_log("AD_REQUEST format=BANNER placement=%{public}@ req=%{public}@", log: ttfiLog, type: .info, placementId, requestId)
    }

    func bannerDidLoad(_ banner: FYBBannerAdView, impressionData: FYBImpressionData) {
        os_log("AD_AVAILABLE format=BANNER placement=%{public}@", log: ttfiLog, type: .info, banner.options.placementId)
    }

    func bannerDidShow(_ banner: FYBBannerAdView, impressionData: FYBImpressionData) {
        os_log(
            "FIRST_IMPRESSION format=BANNER placement=%{public}@ source=%{public}@ payout=%{public}@ %{public}@",
            log: ttfiLog, type: .info,
            banner.options.placementId,
            impressionData.demandSource ?? "unknown",
            impressionData.netPayout?.stringValue ?? "0",
            impressionData.currency ?? "USD"
        )
    }

    func bannerDidFail(toLoad placementId: String, withError error: Error) {
        os_log("AD_ERROR format=BANNER placement=%{public}@ msg=%{public}@", log: ttfiLog, type: .default, placementId, error.localizedDescription)
    }

    func bannerDidClick(_ banner: FYBBannerAdView) {
        os_log("AD_CLICK format=BANNER placement=%{public}@", log: ttfiLog, type: .info, banner.options.placementId)
    }
}
```

### SwiftUI Wrapper (`UIViewRepresentable`)
FairBid has no built-in SwiftUI view — wrap a container `UIView` and guard against repeated `show` calls in `updateUIView`:

```swift
import FairBidSDK
import SwiftUI

struct FairBidBannerView: UIViewRepresentable {
    let placementId: String
    var isMREC: Bool = false

    final class Coordinator {
        var didShow = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        UIView(frame: .zero)
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard !context.coordinator.didShow, FairBid.isStarted() else { return }
        context.coordinator.didShow = true
        let options = FYBBannerOptions(placementId: placementId)
        options.size = isMREC ? .MREC : .smart
        options.position = .bottom
        FYBBanner.show(in: uiView, options: options)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        // Call FYBBanner.destroy(placementId) from owner if placement leaves permanently
    }
}
// Usage: FairBidBannerView(placementId: "YOUR_BANNER_PLACEMENT_ID").frame(height: 50)
// MREC:  FairBidBannerView(placementId: "YOUR_MREC_PLACEMENT_ID", isMREC: true).frame(width: 300, height: 250)
```

---

## 2. Interstitial (`INTERSTITIAL`)

FairBid auto-requests the next interstitial after dismiss by default (unless `FYBInterstitial.disableAutoRequesting(id)` is called).

```swift
import FairBidSDK
import UIKit
import os

final class InterstitialController: NSObject, FYBInterstitialDelegate {
    private let ttfiLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")
    private let placementId: String
    var onAvailabilityChanged: ((Bool) -> Void)?

    init(placementId: String) {
        self.placementId = placementId
        super.init()
        FYBInterstitial.delegate = self
    }

    func preload() {
        FYBInterstitial.request(placementId)
    }

    func showIfReady(from vc: UIViewController? = nil) {
        guard FYBInterstitial.isAvailable(placementId) else {
            FYBInterstitial.request(placementId)
            return
        }
        if let vc = vc {
            let options = FYBShowOptions()
            options.viewController = vc
            FYBInterstitial.show(placementId, options: options)
        } else {
            FYBInterstitial.show(placementId)
        }
    }

    func interstitialWillRequest(_ placementId: String, withRequestId requestId: String) {
        os_log("AD_REQUEST format=INTERSTITIAL placement=%{public}@ req=%{public}@", log: ttfiLog, type: .info, placementId, requestId)
    }

    func interstitialIsAvailable(_ placementId: String) {
        os_log("AD_AVAILABLE format=INTERSTITIAL placement=%{public}@", log: ttfiLog, type: .info, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(true) }
    }

    func interstitialIsUnavailable(_ placementId: String) {
        os_log("AD_UNAVAILABLE format=INTERSTITIAL placement=%{public}@", log: ttfiLog, type: .default, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }

    func interstitialDidShow(_ placementId: String, impressionData: FYBImpressionData) {
        os_log(
            "FIRST_IMPRESSION format=INTERSTITIAL placement=%{public}@ source=%{public}@ payout=%{public}@ %{public}@",
            log: ttfiLog, type: .info,
            placementId,
            impressionData.demandSource ?? "unknown",
            impressionData.netPayout?.stringValue ?? "0",
            impressionData.currency ?? "USD"
        )
    }

    func interstitialDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData) {
        os_log("AD_ERROR format=INTERSTITIAL placement=%{public}@ msg=%{public}@", log: ttfiLog, type: .default, placementId, error.localizedDescription)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }

    func interstitialDidDismiss(_ placementId: String) {
        os_log("AD_HIDE format=INTERSTITIAL placement=%{public}@", log: ttfiLog, type: .info, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }

    func interstitialDidClick(_ placementId: String) {
        os_log("AD_CLICK format=INTERSTITIAL placement=%{public}@", log: ttfiLog, type: .info, placementId)
    }
}
```

---

## 3. Rewarded (`REWARDED`)

Grant the user's reward **strictly** inside `rewardedDidComplete(_:userRewarded:)` when `userRewarded == true` (never in `rewardedDidDismiss`).

```swift
import FairBidSDK
import UIKit
import os

final class RewardedController: NSObject, FYBRewardedDelegate {
    private let ttfiLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")
    private let placementId: String
    var onAvailabilityChanged: ((Bool) -> Void)?
    var onRewardEarned: (() -> Void)?

    init(placementId: String) {
        self.placementId = placementId
        super.init()
        FYBRewarded.delegate = self
    }

    func preload() {
        FYBRewarded.request(placementId)
    }

    func showIfReady(from vc: UIViewController? = nil) {
        guard FYBRewarded.isAvailable(placementId) else {
            FYBRewarded.request(placementId)
            return
        }
        if let vc = vc {
            let options = FYBShowOptions()
            options.viewController = vc
            FYBRewarded.show(placementId, options: options)
        } else {
            FYBRewarded.show(placementId)
        }
    }

    func rewardedWillRequest(_ placementId: String, withRequestId requestId: String) {
        os_log("AD_REQUEST format=REWARDED placement=%{public}@ req=%{public}@", log: ttfiLog, type: .info, placementId, requestId)
    }

    func rewardedIsAvailable(_ placementId: String) {
        os_log("AD_AVAILABLE format=REWARDED placement=%{public}@", log: ttfiLog, type: .info, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(true) }
    }

    func rewardedIsUnavailable(_ placementId: String) {
        os_log("AD_UNAVAILABLE format=REWARDED placement=%{public}@", log: ttfiLog, type: .default, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }

    func rewardedDidShow(_ placementId: String, impressionData: FYBImpressionData) {
        os_log(
            "FIRST_IMPRESSION format=REWARDED placement=%{public}@ source=%{public}@ payout=%{public}@ %{public}@",
            log: ttfiLog, type: .info,
            placementId,
            impressionData.demandSource ?? "unknown",
            impressionData.netPayout?.stringValue ?? "0",
            impressionData.currency ?? "USD"
        )
    }

    func rewardedDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData) {
        os_log("AD_ERROR format=REWARDED placement=%{public}@ msg=%{public}@", log: ttfiLog, type: .default, placementId, error.localizedDescription)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }

    func rewardedDidComplete(_ placementId: String, userRewarded: Bool) {
        os_log("REWARD_COMPLETE placement=%{public}@ rewarded=%{public}d", log: ttfiLog, type: .info, placementId, userRewarded ? 1 : 0)
        if userRewarded {
            DispatchQueue.main.async {
                // TODO: Grant publisher-specific reward (extra life, coins, unlock) here
                self.onRewardEarned?()
            }
        }
    }

    func rewardedDidDismiss(_ placementId: String) {
        os_log("AD_HIDE format=REWARDED placement=%{public}@", log: ttfiLog, type: .info, placementId)
        DispatchQueue.main.async { self.onAvailabilityChanged?(false) }
    }
}
```

---

## 4. Objective-C Quick Reference

```objc
#import <FairBidSDK/FairBidSDK.h>

// Start
FYBStartOptions *options = [FYBStartOptions new];
#ifdef DEBUG
options.logLevel = FYBLoggingLevelVerbose;
#endif
FairBid.delegate = self;
[FairBid startWithAppId:@"YOUR_FAIRBID_APP_ID" options:options];

// Banner
FYBBanner.delegate = self;
FYBBannerOptions *bannerOpts = [[FYBBannerOptions alloc] initWithPlacementId:@"YOUR_BANNER_PLACEMENT_ID" position:FYBBannerAdViewPositionBottom];
[FYBBanner showBannerInView:self.bannerContainer options:bannerOpts];

// Interstitial / Rewarded
FYBInterstitial.delegate = self;
[FYBInterstitial request:@"YOUR_INTERSTITIAL_PLACEMENT_ID"];
if ([FYBInterstitial isAvailable:@"YOUR_INTERSTITIAL_PLACEMENT_ID"]) {
    [FYBInterstitial show:@"YOUR_INTERSTITIAL_PLACEMENT_ID"];
}
```
