#!/usr/bin/env bash
# FairBid iOS Integration — Deterministic Pre-Flight Scanner
# Scans an iOS project in <1s before the agent modifies any file.
# Detects .xcworkspace / .xcodeproj / Package.swift / Podfile, Swift vs ObjC,
# UIKit vs SwiftUI, Bundle ID, IPHONEOS_DEPLOYMENT_TARGET (<15.0 blocker),
# mandatory -ObjC linker flag, Info.plist checks (ATT, ATS, SKAdNetwork, AdMob),
# existing competing mediation / legacy CocoaPods FairBid, and iOS Simulators.
#
# Usage: bash preflight_ios.sh [PROJECT_DIR] [--json|--markdown]

set -euo pipefail

PROJECT_DIR="."
FORMAT="markdown"
for arg in "$@"; do
  case "$arg" in
    --json) FORMAT="json" ;;
    --markdown|--md) FORMAT="markdown" ;;
    -h|--help)
      echo "Usage: bash preflight_ios.sh [PROJECT_DIR] [--json|--markdown]"
      exit 0
      ;;
    *)
      if [ -d "$arg" ]; then
        PROJECT_DIR="$arg"
      fi
      ;;
  esac
done

PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is required for preflight_ios.sh" >&2
  exit 1
fi

python3 - "$PROJECT_DIR" "$FORMAT" <<'PYEOF'
import json
import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
fmt = sys.argv[2]

def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return ""

SKIP_DIRS = {".git", ".build", "Pods", "DerivedData", "Carthage", "build", ".fairbid", ".fairbid-derived-data", ".agents", ".claude", ".cursor"}

def find_files(pattern: str, max_depth: int = 3):
    results = []
    for p in root.rglob(pattern):
        rel_parts = p.relative_to(root).parts
        if len(rel_parts) > max_depth + 1:
            continue
        if any(part in SKIP_DIRS for part in rel_parts[:-1]):
            continue
        results.append(p)
    return sorted(results)

workspaces = [p for p in find_files("*.xcworkspace", 2) if not str(p).endswith(".xcodeproj/project.xcworkspace")]
xcodeprojs = find_files("*.xcodeproj", 2)
package_swift = root / "Package.swift" if (root / "Package.swift").is_file() else None
podfile = root / "Podfile" if (root / "Podfile").is_file() else None

primary_proj = xcodeprojs[0] if xcodeprojs else None
pbxproj = primary_proj / "project.pbxproj" if primary_proj and (primary_proj / "project.pbxproj").is_file() else None
pbx_txt = read_text(pbxproj) if pbxproj else ""
pkg_txt = read_text(package_swift) if package_swift else ""
pod_txt = read_text(podfile) if podfile else ""

# Extract deployment target, bundle ID, and -ObjC from project.pbxproj / Package.swift
dep_targets = [float(m) for m in re.findall(r"IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([0-9]+(?:\.[0-9]+)?)", pbx_txt)]
if not dep_targets and pkg_txt:
    pm = re.search(r"\.iOS\(\.v([0-9]+)\)", pkg_txt)
    if pm:
        dep_targets.append(float(pm.group(1)))
min_ios = min(dep_targets) if dep_targets else None

bundle_ids = re.findall(r"PRODUCT_BUNDLE_IDENTIFIER\s*=\s*\"?([^\";\n]+)\"?;", pbx_txt)
app_bundle_id = next((b for b in bundle_ids if not b.endswith("Tests") and not b.endswith("UITests")), bundle_ids[0] if bundle_ids else None)

has_objc_flag = bool(re.search(r"OTHER_LDFLAGS\s*=\s*(?:\([^;]*-ObjC[^;]*\)|[^\n;]*-ObjC)", pbx_txt, flags=re.DOTALL))

# Locate primary Info.plist
plist_candidates = [
    p for p in find_files("*Info.plist", 4)
    if "Tests" not in p.name and "UITests" not in str(p)
]
info_plist = plist_candidates[0] if plist_candidates else None
plist_data = {}
if info_plist:
    try:
        with open(info_plist, "rb") as fh:
            plist_data = plistlib.load(fh)
    except Exception:
        plist_data = {}

has_att_desc = "NSUserTrackingUsageDescription" in plist_data
ats = plist_data.get("NSAppTransportSecurity")
has_ats_arbitrary = isinstance(ats, dict) and bool(ats.get("NSAllowsArbitraryLoads"))
skad_items = plist_data.get("SKAdNetworkItems")
skad_count = len(skad_items) if isinstance(skad_items, list) else 0
admob_app_id = plist_data.get("GADApplicationIdentifier")

# Detect language and UI stack
swift_files = [p for p in find_files("*.swift", 6) if "Tests" not in str(p)]
objc_files = [p for p in find_files("*.m", 6) + find_files("*.mm", 6) if "Tests" not in str(p)]
primary_language = "swift" if len(swift_files) >= len(objc_files) and swift_files else ("objc" if objc_files else "unknown")

sample_code = "\n".join(read_text(f) for f in (swift_files + objc_files)[:40])
uses_swiftui = "import SwiftUI" in sample_code
uses_uikit = "import UIKit" in sample_code or "#import <UIKit/UIKit.h>" in sample_code or bool(find_files("*.storyboard", 4))

if uses_swiftui and uses_uikit:
    ui_stack = "hybrid-swiftui-uikit"
elif uses_swiftui:
    ui_stack = "swiftui"
else:
    ui_stack = "uikit"

# Scan for existing ad SDKs, CocoaPods FairBid, competing mediations
all_meta = "\n".join([pbx_txt, pkg_txt, pod_txt, sample_code])
existing_sdks = []
signatures = [
    ("FairBid SPM", r"FairBid-iOS-SPM|SPM-FairBid-iOS|FairBidSDK"),
    ("FairBid CocoaPods (Legacy)", r"pod\s+['\"]FairBidSDK['\"]"),
    ("DT Exchange / FMPAdapter", r"Fyber_Marketplace_SDK|Fyber_FMPAdapter|IASDKCore"),
    ("AppLovin MAX", r"AppLovin-MAX-Swift-Package|AppLovinSDK|pod\s+['\"]AppLovinSDK['\"]"),
    ("AppLovin Fyber Adapter", r"AppLovinMediationFyberAdapter"),
    ("Google AdMob / GMA", r"swift-package-manager-google-mobile-ads|GoogleMobileAds|Google-Mobile-Ads-SDK"),
    ("IronSource / LevelPlay", r"LevelPlay-Swift-Package|IronSourceSDK|UnityMediationSDK"),
    ("Meta Audience Network", r"FBAudienceNetwork"),
    ("Pangle", r"AdsGlobalPackage|Ads-Global"),
    ("Mintegral", r"MintegralAdSDK"),
    ("Liftoff / Vungle", r"VungleAdsSDK"),
    ("Unity Ads", r"unity-ads-swift-package|UnityAds"),
    ("Verve HyBid", r"hybid-ios-spm-sdk|HyBid"),
    ("InMobi", r"InMobiSDK"),
]
for label, pat in signatures:
    if re.search(pat, all_meta):
        existing_sdks.append(label)

blockers = []
warnings = []

if min_ios is not None and min_ios < 15.0:
    blockers.append(f"IPHONEOS_DEPLOYMENT_TARGET={min_ios} < 15.0 (FairBid iOS SDK 3.68.1 requires iOS 15.0+)")

if pbxproj and not has_objc_flag:
    blockers.append("Missing mandatory `-ObjC` in OTHER_LDFLAGS (FairBid.start fails with 'FMPAdapter not found' or unloaded Objective-C categories without `-ObjC`)")

if "FairBid CocoaPods (Legacy)" in existing_sdks:
    blockers.append("Legacy CocoaPods `pod 'FairBidSDK'` detected — migrate to Swift Package Manager (`https://github.com/DigitalTurbine/FairBid-iOS-SPM`) to match this workflow and avoid duplicate symbols.")

competing = [s for s in existing_sdks if s in {"AppLovin MAX", "AppLovin Fyber Adapter", "IronSource / LevelPlay"}]
if competing:
    blockers.append(
        f"EXISTING MEDIATION DETECTED ({', '.join(competing)}): "
        "Migrate cleanly to FairBid or follow strict isolation rules in references/setup-and-spm.md."
    )

if admob_app_id and re.search(r"ca-app-pub-x+~y+", str(admob_app_id), re.IGNORECASE):
    blockers.append("Placeholder GADApplicationIdentifier (`ca-app-pub-xxx~yyy`) in Info.plist — crashes at launch! Replace with real ID or Google iOS test ID `ca-app-pub-3940256099942544~1458002511`.")

if not has_att_desc:
    warnings.append("Missing `NSUserTrackingUsageDescription` in Info.plist (recommended for ATT / IDFA).")
if not has_ats_arbitrary:
    warnings.append("`NSAppTransportSecurity.NSAllowsArbitraryLoads` is not enabled in Info.plist (needed for `http://` VAST trackers).")
if skad_count == 0:
    warnings.append("No `SKAdNetworkItems` in Info.plist — run `resolve_networks_ios.py` to merge deduplicated SKAdNetwork IDs.")

# Check Xcode / Simulator availability
xcode_ok = bool(shutil.which("xcodebuild"))
simulators = []
if shutil.which("xcrun"):
    try:
        out = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"], stderr=subprocess.DEVNULL, timeout=4, text=True)
        sim_json = json.loads(out)
        for runtime, devs in sim_json.get("devices", {}).items():
            if "iOS" not in runtime:
                continue
            for d in devs:
                if d.get("isAvailable") and "iPhone" in d.get("name", ""):
                    simulators.append(f"{d['name']} ({d['state']})")
    except Exception:
        pass

report = {
    "project_root": str(root),
    "files": {
        "xcworkspace": str(workspaces[0].relative_to(root)) if workspaces else None,
        "xcodeproj": str(primary_proj.relative_to(root)) if primary_proj else None,
        "package_swift": "Package.swift" if package_swift else None,
        "podfile": "Podfile" if podfile else None,
        "info_plist": str(info_plist.relative_to(root)) if info_plist else None,
    },
    "build_settings": {
        "min_ios": min_ios,
        "bundle_id": app_bundle_id,
        "has_objc_linker_flag": has_objc_flag,
    },
    "codebase": {
        "primary_language": primary_language,
        "swift_file_count": len(swift_files),
        "objc_file_count": len(objc_files),
        "ui_stack": ui_stack,
    },
    "plist_checks": {
        "has_att_description": has_att_desc,
        "has_ats_arbitrary_loads": has_ats_arbitrary,
        "skadnetwork_count": skad_count,
        "gad_application_identifier": admob_app_id,
    },
    "mediation_scan": {
        "existing_sdks": existing_sdks,
        "competing_mediations": competing,
    },
    "environment": {
        "xcodebuild_available": xcode_ok,
        "ios_simulators": simulators[:6],
    },
    "blockers": blockers,
    "warnings": warnings,
}

if fmt == "json":
    print(json.dumps(report, indent=2))
else:
    print("# FairBid iOS Pre-Flight Scan Report")
    print()
    proj_desc = report["files"]["xcworkspace"] or report["files"]["xcodeproj"] or report["files"]["package_swift"] or "unknown"
    print(f"- **Project:** `{report['project_root']}` (`{proj_desc}`)")
    print(f"- **Target Settings:** `min_iOS={min_ios if min_ios is not None else '?'}` | `bundleId={app_bundle_id or 'UNKNOWN'}` | `-ObjC={'YES' if has_objc_flag else 'MISSING'}`")
    print(f"- **Codebase:** `{primary_language}` ({len(swift_files)} swift / {len(objc_files)} objc) | UI: `{ui_stack}`")
    print(f"- **Info.plist (`{report['files']['info_plist'] or 'none'}`):** ATT=`{has_att_desc}` | ATS=`{has_ats_arbitrary}` | SKAdNetwork=`{skad_count}` | AdMob ID=`{admob_app_id or 'none'}`")
    print(f"- **Existing Ad SDKs:** {', '.join(existing_sdks) if existing_sdks else 'None (clean slate — optimal for TTFI)'}")
    print(f"- **Live Verification:** `xcodebuild={'yes' if xcode_ok else 'no'}` | Simulators: `{', '.join(simulators[:3]) if simulators else 'none detected'}`")
    if blockers:
        print()
        print("## Blockers (Resolve in Stage 1 Before Wiring Ads)")
        for b in blockers:
            print(f"- **[BLOCKER]** {b}")
    if warnings:
        print()
        print("## Warnings")
        for w in warnings:
            print(f"- **[WARN]** {w}")
    if not blockers and not warnings:
        print()
        print("## Status: CLEAN SLATE — Ready for fast-path Stage 1 integration")
PYEOF
