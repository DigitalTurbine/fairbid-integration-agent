# iOS Mediation Networks (TPN SPM Packages & `Info.plist`)

**Never guess iOS TPN versions, SPM URLs, or `SKAdNetworkIdentifier` lists from memory.** Always run the bundled deterministic resolver against Digital Turbine's live public `adapters_list.xml`:

```bash
python3 <skill-dir>/scripts/resolve_networks_ios.py \
  --networks "DT Exchange,AdMob,Pangle,AppLovin" \
  --sdk 3.68.1 \
  --format spm
```

Available `--format` values:
- `spm` — `Package.swift` dependency + product entries, Xcode SPM table, and merged deduplicated `Info.plist` XML (`SKAdNetworkItems`, `NSAppTransportSecurity`, `GADApplicationIdentifier`).
- `plist` — Raw merged `Info.plist` XML snippet only (ready to paste inside `<dict>`).
- `json` — Structured JSON for automated patching.

## Critical iOS TPN Rules

1. **DT Exchange (`Marketplace`)** is bundled inside `FairBid-iOS-SPM` (`FMPAdapter` `8.5.4` in FairBid `3.68.1`) — no separate SPM package is needed.
2. **AdMob / Google Ad Manager (`GoogleMobileAds`) Startup Crash Guard:**
   - Adding `GoogleMobileAds` without `GADApplicationIdentifier` (or with placeholder `ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy`) crashes on launch with `GADInvalidInitializationException`.
   - `resolve_networks_ios.py` automatically replaces the placeholder with Google's official crash-safe iOS sample App ID **`ca-app-pub-3940256099942544~1458002511`** (with a `TODO` comment) so TTFI verification works immediately. Pass `--no-safe-admob-id` only if you want the raw placeholder.
3. **Deduplicated `SKAdNetworkItems`:**
   - Every mediated TPN declares overlapping `SKAdNetworkIdentifier` entries. `resolve_networks_ios.py` automatically merges and deduplicates all `<string>*.skadnetwork</string>` entries across all requested networks into a single clean `<key>SKAdNetworkItems</key>` array.
4. **System Frameworks & Linker Flags:**
   - Keep **`-ObjC`** in `OTHER_LDFLAGS` (mandatory for FairBid, AdMob, AppLovin, and Meta).
   - Some adapters (e.g., Pangle) list additional system libraries (`libresolv.9.tbd`, `libc++.tbd`, `libz.tbd`, `libsqlite3.tbd`, `libbz2.tbd`, `libxml2.tbd`, `libiconv.tbd`) — `resolve_networks_ios.py` surfaces them automatically.
