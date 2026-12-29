# iOS Privacy, Consent, ATT & TCF Purpose 1

Verified against FairBid iOS SDK `3.68.1` public headers (`FYBUserInfo.h`, `FYBStartOptions.h`, `FYBConsentUtils.h`).

---

## 1. Privacy APIs (Set Before `FairBid.start(...)`)

| Regulation | Swift API | Objective-C API | Notes |
|---|---|---|---|
| **GDPR** | `FairBid.user().gdprConsent = true` | `FairBid.user.GDPRConsent = YES;` | Set **only** when the user has explicitly granted/denied consent. Setting `false` before `start` blocks the TCF consent gate. |
| **LGPD** | `FairBid.user().lgpdConsent = true` | `FairBid.user.LGPDConsent = YES;` | Set only when explicitly known. |
| **CCPA / US Privacy** | `FairBid.user().iabusPrivacyString = "1YNN"` | `FairBid.user.IABUSPrivacyString = @"1YNN";` | `"1YNN"` = consent, `"1YYN"` = opt-out. Also auto-reads `UserDefaults` key `"IABUSPrivacy_String"`. |
| **COPPA / Child** | `options.isChild = true` | `options.isChild = YES;` | **CRITICAL:** On **`FYBStartOptions`**, NOT `FairBid.user()`! |
| **TCF v2 (IAB CMP)** | Automatic (`UserDefaults.standard`) | Automatic (`NSUserDefaults`) | Auto-reads `IABTCF_TCString`, `IABTCF_gdprApplies`, `IABTCF_AddtlConsent`. Inspect vendor status via `FairBid.consentUtils().getConsentStatus(vendorId)`. |

### TCF Purpose 1 Start Gate (Important!)
If a CMP stored a TCF v2 string in `UserDefaults` that **denies Purpose 1**, `FairBid.start(...)` refuses to start (`FairBid.isStarted() == false`) and fires `FairBidDelegate.mediationFailedToStartWithError(_:)`.

---

## 2. App Tracking Transparency (ATT / IDFA)

FairBid automatically reads `ATTrackingManager.trackingAuthorizationStatus` once requested.

1. Add `NSUserTrackingUsageDescription` to `Info.plist`.
2. Request authorization when the app becomes active (iOS 15+ ignores calls made before the app reaches `.active`):

```swift
import AppTrackingTransparency
import FairBidSDK

func requestATTIfNeeded() {
    guard #available(iOS 14.5, *) else { return }
    guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
    ATTrackingManager.requestTrackingAuthorization { _ in
        // FairBid reads the updated ATT status automatically on subsequent ad requests.
    }
}
```

---

## 3. Reusable Privacy Helper Template

```swift
import FairBidSDK
import os

private let privacyLog = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")

func applyPrivacyConsent(
    gdprConsent: Bool? = nil,
    lgpdConsent: Bool? = nil,
    usPrivacyString: String? = nil
) {
    // TODO: Wire real values from your CMP (UMP / Usercentrics / OneTrust) before release.
    if let gdpr = gdprConsent {
        FairBid.user().gdprConsent = gdpr
    }
    if let lgpd = lgpdConsent {
        FairBid.user().lgpdConsent = lgpd
    }
    if let usp = usPrivacyString {
        FairBid.user().iabusPrivacyString = usp
    }
    os_log("PRIVACY_HOOK_READY", log: privacyLog, type: .info)
}
```
