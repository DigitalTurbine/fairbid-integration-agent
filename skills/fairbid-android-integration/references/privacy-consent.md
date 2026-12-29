# Privacy, Consent & TCF Purpose 1 Enforcement

Verified against FairBid Android SDK `3.68.1` public APIs (`UserInfo` and `FairBid`).

---

## 1. Centralized Consent Helper (Always Wire with TODOs)

Forward user consent choices to FairBid **before or immediately after** `FairBid.start()`, and whenever the user updates preferences in your CMP or app settings. Never hardcode `true` or `false` for production.

```kotlin
import android.content.Context
import com.fyber.fairbid.user.UserInfo

// TODO: Wire real consent signals from your CMP (e.g. UMP, OneTrust, Usercentrics) or settings.
// Re-invoke this whenever the user updates privacy choices.
fun applyPrivacyConsent(context: Context) {
    // GDPR (EU/EEA): call only when the user explicitly granted or denied consent
    // UserInfo.setGdprConsent(hasGdprConsent, context)

    // LGPD (Brazil): call only when the user explicitly granted or denied consent
    // UserInfo.setLgpdConsent(hasLgpdConsent, context)

    // CCPA (US): pass IAB US Privacy String from your CMP, or null to clear
    // UserInfo.setIabUsPrivacyString(iabUsPrivacyString, context)

    // Personalized ads opt-in (pass false to zero out ad ID)
    // UserInfo.setPersonalizedAdsConsent(hasPersonalizedAdsConsent, context)
}
```

### COPPA / Child-Directed Compliance (Must Be Set Before `.start(activity)`)
If the app targets children or requires Google Families / COPPA compliance:
```kotlin
FairBid.configureForAppId(FAIRBID_APP_ID)
    .setUserAChild(true)       // notifies mediated SDKs of COPPA restrictions
    .disableAdvertisingId()    // optional: disables GAID for Google Families compliance
    .start(this)
```

---

## 2. TCF Purpose 1 Startup Trap (FairBid `3.68+`)

In FairBid `3.68+`, `FairBid.start()` checks IAB TCF v2 consent on startup:
- If a CMP wrote a TCF string to `SharedPreferences` **without Purpose 1 consent** ("Store and/or access information on a device"), FairBid **disables itself for the entire app session**, invokes `FairBidListener.mediationFailedToStart(...)`, and logs:
  `FairBid not started! Consent for TCF Purpose 1 (store and/or access information on a device) is required.`
- **TTFI impact:** Always wire `FairBidListener.mediationFailedToStart` so you immediately see this in Logcat instead of silently wondering why no ads ever load. Ensure the CMP obtains Purpose 1 consent before calling `FairBid.start(activity)` (or restart the session after consent is granted).
