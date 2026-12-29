# iOS Time-to-First-Impression (TTFI) Rapid Triage Guide

---

## 1. Fast Simulator Diagnostic Commands

```bash
# Stream FairBid SDK + FairBidTTFI unified logs (all messages are %{public}@):
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "com.fyber.fairbid"'

# Capture recent FairBid logs from last 2 minutes:
xcrun simctl spawn booted log show --last 2m --style compact --predicate 'subsystem == "com.fyber.fairbid"'
```

**Built-in Visual Debugger:** Call `FairBid.presentTestSuite()` in `#if DEBUG` builds (after `FairBid.start`) to check SDK start status, every mediated network's green/red status, and trigger one-tap Test Fills.

---

## 2. Failure → Instant Fix Matrix

| Symptom / Log Message | Root Cause | 1-Step Fix |
|---|---|---|
| `FMPAdapter not found.` / `FairBid could not start` | Missing `-ObjC` linker flag or `FMPAdapter` not linked | Add **`-ObjC`** to app target **Build Settings → Other Linker Flags (`OTHER_LDFLAGS`)** and confirm `FairBidSDK` SPM product is linked. |
| `**WARNING** FairBid detected that an Objective-C category wasn't loaded.` | Missing `-ObjC` linker flag | Add **`-ObjC`** to `OTHER_LDFLAGS` for both Debug and Release configurations. |
| Banner / Interstitial / Rewarded failure callback never fires in Swift | Silent Swift bridging mismatch (`bannerDidFailToLoad` / `interstitialDidFailToShow` / `rewardedDidFailToShow`) | Rename to exact bridged selectors: `bannerDidFail(toLoad:withError:)`, `interstitialDidFail(toShow:withError:impressionData:)`, `rewardedDidFail(toShow:withError:impressionData:)`. |
| `GADInvalidInitializationException` / crash on launch after adding AdMob | Missing or placeholder `GADApplicationIdentifier` (`ca-app-pub-xxx~yyy`) in `Info.plist` | Set real AdMob iOS App ID, or Google's crash-safe iOS test ID `ca-app-pub-3940256099942544~1458002511` with a `TODO`. |
| `Compiling for iOS 13.0 / 14.0, but module 'FairBidSDK' has a minimum deployment target of iOS 15.0` | Target deployment target `< 15.0` | Raise `IPHONEOS_DEPLOYMENT_TARGET` to **`15.0`** (or higher) in project & target Build Settings. |
| `mediationFailedToStartWithError` / `FairBid.isStarted() == false` | CMP stored a TCF v2 string denying Purpose 1, or `FairBid.user().gdprConsent = false` set before start | Grant Purpose 1 consent in CMP (or clear stale `IABTCF_TCString` in simulator) and restart. |
| Video/VAST ad fails to load or tracks silently fail | App Transport Security (ATS) blocking `http://` VAST assets/trackers | Add `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = true` in `Info.plist`. |
| Native ad fails to compile (`FYBNative.destroy`, `nativeAd.bind`, `callToActionText`) | Legacy or hallucinated Native API signatures | Follow `references/formats-native.md`: concrete `FYBNativeAdView`, `adView.setNativeAd(nativeAd)`, `adView.destroy()`, `nativeAd.callToAction`. |
| AdMob Native media view renders 0×0 or blank | Auto Layout pass completed before mediated media view attached | Call `DispatchQueue.main.async { adView.setNeedsLayout(); adView.layoutIfNeeded() }` right after `adView.setNativeAd(nativeAd)` and ensure `mediaView >= 120×120 pt`. |
| `Ad request completed with no fill` | Bundle ID mismatch with FairBid Console, paused placement, or no demand | Verify Bundle ID matches Console; call `FairBid.presentTestSuite()` to inspect placement & network status and trigger test fills. |
| Duplicate symbol linker errors (`IASDKCore` / `FairBidSDK`) | Legacy CocoaPods `FairBidSDK`/`Fyber_Marketplace_SDK` mixed with `FairBid-iOS-SPM` | Remove legacy CocoaPods Fyber pods and run `pod install` / `pod deintegrate`. |
