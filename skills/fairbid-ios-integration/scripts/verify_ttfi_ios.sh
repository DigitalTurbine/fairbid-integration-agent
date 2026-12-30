#!/usr/bin/env bash
# FairBid iOS Integration — Time-to-First-Impression (TTFI) Verifier
#
# Runs up to 3 verification gates:
#   Gate 1 (always): Static audit (SPM/FairBidSDK dep, iOS 15.0+, mandatory -ObjC
#                    linker flag, silent Swift bridging traps like bannerDidFailToLoad /
#                    interstitialDidFailToShow / rewardedDidFailToShow / FYBLogLevel /
#                    FYBMediationDelegate, outdated Native APIs, Info.plist AdMob crash
#                    placeholder, FairBid.start call, FairBidTTFI os_log markers).
#   Gate 2 (--build): Builds iOS Simulator .app via xcodebuild.
#   Gate 3 (--sim):   Boots iOS Simulator, installs & launches built .app, streams
#                     unified os_log (subsystem == "com.fyber.fairbid") non-blockingly,
#                     measures exact Time-to-First-Impression (ms), and diagnoses
#                     runtime blockers automatically.
#
# Usage:
#   bash verify_ttfi_ios.sh [PROJECT_DIR] [--build] [--sim] [--sim-only] [--scheme=NAME] [--bundle-id=ID] [--timeout=25]

set -euo pipefail

PROJECT_DIR="."
RUN_BUILD=false
RUN_SIM=false
SIM_TIMEOUT=25
SCHEME=""
BUNDLE_ID=""
SIM_NAME=""

for arg in "$@"; do
  case "$arg" in
    --build) RUN_BUILD=true ;;
    --sim) RUN_SIM=true; RUN_BUILD=true ;;
    --sim-only) RUN_SIM=true ;;
    --timeout=*) SIM_TIMEOUT="${arg#*=}" ;;
    --scheme=*) SCHEME="${arg#*=}" ;;
    --bundle-id=*) BUNDLE_ID="${arg#*=}" ;;
    --simulator=*) SIM_NAME="${arg#*=}" ;;
    -h|--help)
      echo "Usage: bash verify_ttfi_ios.sh [PROJECT_DIR] [--build] [--sim] [--sim-only] [--scheme=NAME] [--bundle-id=ID] [--timeout=25]"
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
  echo "Error: python3 is required for verify_ttfi_ios.sh" >&2
  exit 1
fi

echo "========================================"
echo " FairBid iOS TTFI Verifier — Gate 1: Static Audit"
echo "========================================"

META_FILE="$(mktemp)"
python3 - "$PROJECT_DIR" "$META_FILE" <<'PYEOF'
import plistlib
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
meta_out = Path(sys.argv[2])

SKIP_DIRS = {".git", ".build", "Pods", "DerivedData", "Carthage", "build", ".fairbid", ".fairbid-derived-data", ".agents", ".claude", ".cursor"}

def read_text(p: Path) -> str:
    try:
        return p.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return ""

def find_files(pattern: str, max_depth: int = 6):
    res = []
    for p in root.rglob(pattern):
        parts = p.relative_to(root).parts
        if len(parts) > max_depth + 1:
            continue
        if any(part in SKIP_DIRS for part in parts[:-1]):
            continue
        res.append(p)
    return sorted(res)

workspaces = [p for p in find_files("*.xcworkspace", 2) if not str(p).endswith(".xcodeproj/project.xcworkspace")]
xcodeprojs = find_files("*.xcodeproj", 2)
package_swift = root / "Package.swift" if (root / "Package.swift").is_file() else None
podfile = root / "Podfile" if (root / "Podfile").is_file() else None

primary_proj = xcodeprojs[0] if xcodeprojs else None
pbxproj = primary_proj / "project.pbxproj" if primary_proj and (primary_proj / "project.pbxproj").is_file() else None
pbx_txt = read_text(pbxproj) if pbxproj else ""
pkg_txt = read_text(package_swift) if package_swift else ""
pod_txt = read_text(podfile) if podfile else ""
meta_txt = "\n".join([pbx_txt, pkg_txt, pod_txt])

code_files = [p for p in find_files("*.swift", 6) + find_files("*.m", 6) + find_files("*.mm", 6) + find_files("*.h", 6) if "Tests" not in str(p)]
all_code = "\n".join(read_text(f) for f in code_files)

fails = []
warns = []
passes = []

# 1. FairBid SDK configured (SPM preferred)
if re.search(r"FairBid-iOS-SPM|SPM-FairBid-iOS|FairBidSDK", meta_txt):
    if re.search(r"pod\s+['\"]FairBidSDK['\"]", pod_txt):
        warns.append("Legacy CocoaPods `pod 'FairBidSDK'` found — prefer Swift Package Manager (`https://github.com/DigitalTurbine/FairBid-iOS-SPM`) and remove duplicate CocoaPods entries.")
    else:
        passes.append("FairBid iOS SDK SPM dependency configured")
else:
    fails.append("Missing FairBid iOS SDK dependency (`https://github.com/DigitalTurbine/FairBid-iOS-SPM`, product `FairBidSDK`).")

# 2. Deployment target >= 15.0
dep_targets = [float(m) for m in re.findall(r"IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([0-9]+(?:\.[0-9]+)?)", pbx_txt)]
if not dep_targets and pkg_txt:
    pm = re.search(r"\.iOS\(\.v([0-9]+)\)", pkg_txt)
    if pm:
        dep_targets.append(float(pm.group(1)))
if dep_targets:
    min_ios = min(dep_targets)
    if min_ios < 15.0:
        fails.append(f"IPHONEOS_DEPLOYMENT_TARGET={min_ios} < 15.0 — FairBid iOS SDK 3.68.1 requires iOS 15.0+.")
    else:
        passes.append(f"iOS deployment target OK ({min_ios}+)")

# 3. Mandatory -ObjC linker flag
if pbxproj:
    if re.search(r"OTHER_LDFLAGS\s*=\s*(?:\([^;]*-ObjC[^;]*\)|[^\n;]*-ObjC)", pbx_txt, flags=re.DOTALL):
        passes.append("Mandatory `-ObjC` linker flag present in OTHER_LDFLAGS")
    else:
        fails.append("Missing mandatory `-ObjC` in OTHER_LDFLAGS — FairBid.start fails with 'FMPAdapter not found' or unloaded Objective-C categories.")

# 4. Verified Swift bridging & hallucinated API traps
bad_patterns = [
    (r"func\s+bannerDidFailToLoad\s*\(", "Silent Swift bridging trap `bannerDidFailToLoad` — must be `func bannerDidFail(toLoad placementId: String, withError error: Error)`!"),
    (r"func\s+interstitialDidFailToShow\s*\(", "Silent Swift bridging trap `interstitialDidFailToShow` — must be `func interstitialDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)`!"),
    (r"func\s+rewardedDidFailToShow\s*\(", "Silent Swift bridging trap `rewardedDidFailToShow` — must be `func rewardedDidFail(toShow placementId: String, withError error: Error, impressionData: FYBImpressionData)`!"),
    (r"FYBBanner\.showBanner\s*\(", "Wrong Swift method `FYBBanner.showBanner(...)` — must be `FYBBanner.show(in: view, options: options)`!"),
    (r"\bFYBLogLevel\b", "Wrong enum `FYBLogLevel` — must be `FYBLoggingLevel`."),
    (r"FairBid\.setLogLevel\s*\(", "Non-existent `FairBid.setLogLevel(...)` — set `options.logLevel = .verbose` on `FYBStartOptions`."),
    (r"\bFYBMediationDelegate\b", "Wrong protocol `FYBMediationDelegate` — must be `FairBidDelegate`."),
    (r"FYBNative\.destroy\s*\(", "Outdated/non-existent `FYBNative.destroy(...)` — call `adView.destroy()` on `FYBNativeAdView`."),
    (r"FYBNative\.delegate\b", "Outdated/non-existent `FYBNative.delegate` — pass `delegate:` to `FYBNative.request(_:delegate:options:)`."),
    (r"\.callToActionText\b", "Outdated/non-existent `.callToActionText` — use `nativeAd.callToAction`."),
    (r"\.bind\s*\(\s*to:", "Outdated/non-existent `nativeAd.bind(to:)` — use `adView.setNativeAd(nativeAd)`."),
]
bad_found = False
for pat, msg in bad_patterns:
    if re.search(pat, all_code):
        fails.append(msg)
        bad_found = True
if not bad_found:
    passes.append("No silent Swift delegate-bridging traps or outdated/hallucinated FairBid iOS APIs found")

# 5. FairBid.start call
start_files = [f for f in code_files if re.search(r"FairBid\.start\s*\(|\[FairBid\s+startWithAppId:", read_text(f))]
if not start_files:
    fails.append("No `FairBid.start(withAppId:...)` / `[FairBid startWithAppId:...]` call found in source.")
else:
    passes.append(f"FairBid initialization found in {', '.join(str(f.relative_to(root)) for f in start_files)}")
    if "YOUR_APP_ID_HERE" in all_code:
        warns.append("Placeholder `YOUR_APP_ID_HERE` still in source — replace with your FairBid Console App ID before testing live demand.")

# 6. Info.plist checks
plist_candidates = [p for p in find_files("*Info.plist", 4) if "Tests" not in p.name and "UITests" not in str(p)]
if plist_candidates:
    pdata = {}
    try:
        with open(plist_candidates[0], "rb") as fh:
            pdata = plistlib.load(fh)
    except Exception:
        pass
    gad = pdata.get("GADApplicationIdentifier")
    if gad and re.search(r"ca-app-pub-x+~y+", str(gad), re.IGNORECASE):
        fails.append("Unreplaced AdMob placeholder `ca-app-pub-xxx~yyy` in Info.plist — crashes at launch! Use real ID or Google iOS test ID `ca-app-pub-3940256099942544~1458002511`.")
    elif gad:
        passes.append(f"GADApplicationIdentifier configured ({gad})")
    if "NSUserTrackingUsageDescription" in pdata:
        passes.append("NSUserTrackingUsageDescription present in Info.plist")
    else:
        warns.append("NSUserTrackingUsageDescription missing in Info.plist (recommended for ATT / IDFA).")
    ats = pdata.get("NSAppTransportSecurity")
    if isinstance(ats, dict) and ats.get("NSAllowsArbitraryLoads"):
        passes.append("NSAppTransportSecurity.NSAllowsArbitraryLoads enabled")
    else:
        warns.append("NSAppTransportSecurity.NSAllowsArbitraryLoads not set in Info.plist (needed for http:// VAST trackers).")

# 7. Native checks (if FYBNative used)
if "FYBNative.request" in all_code or "FYBNativeAdView" in all_code:
    if "setNativeAd(" not in all_code:
        fails.append("Native integration missing `adView.setNativeAd(nativeAd)`.")
    if "adChoicesView" not in all_code:
        fails.append("Native integration missing mandatory `adChoicesView` binding.")
    if ".destroy()" not in all_code and "destroy]" not in all_code:
        warns.append("Native integration does not call `adView.destroy()` on teardown.")
    else:
        passes.append("FYBNativeAdView binding and destroy() lifecycle verified")

# 8. TTFI telemetry check
if "FairBidTTFI" in all_code:
    passes.append("Structured `FairBidTTFI` os_log markers wired")
else:
    warns.append("No `FairBidTTFI` os_log markers found (Gate 3 will fall back to raw `com.fyber.fairbid` SDK logs).")

for p in passes:
    print(f"  [PASS] {p}")
for w in warns:
    print(f"  [WARN] {w}")
for fl in fails:
    print(f"  [FAIL] {fl}")

bundle_ids = re.findall(r"PRODUCT_BUNDLE_IDENTIFIER\s*=\s*\"?([^\";\n]+)\"?;", pbx_txt)
detected_bid = next((b for b in bundle_ids if not b.endswith("Tests") and not b.endswith("UITests")), bundle_ids[0] if bundle_ids else "")
ws_rel = str(workspaces[0].relative_to(root)) if workspaces else ""
proj_rel = str(primary_proj.relative_to(root)) if primary_proj else ""
default_scheme = primary_proj.stem if primary_proj else ""
meta_out.write_text(f"{ws_rel}|{proj_rel}|{default_scheme}|{detected_bid}|{len(fails)}|{len(warns)}\n", encoding="utf-8")
PYEOF

STATIC_META="$(cat "$META_FILE")"
rm -f "$META_FILE"
IFS='|' read -r WS_REL PROJ_REL DEFAULT_SCHEME DETECTED_BID STATIC_FAILS STATIC_WARNS <<< "$STATIC_META"
[ -z "$SCHEME" ] && SCHEME="$DEFAULT_SCHEME"
[ -z "$BUNDLE_ID" ] && BUNDLE_ID="$DETECTED_BID"

if [ "$STATIC_FAILS" -gt 0 ]; then
  echo ""
  echo "Gate 1 FAILED with $STATIC_FAILS blocker(s). Fix above [FAIL] items before proceeding."
  exit 1
fi
echo "Gate 1 PASSED ($STATIC_WARNS warning(s))."

# --- GATE 2: XCODEBUILD (SIMULATOR) ---
DERIVED_DIR="$PROJECT_DIR/.fairbid-derived-data"
APP_BUNDLE_PATH=""
if [ "$RUN_BUILD" = true ]; then
  echo ""
  echo "========================================"
  echo " FairBid iOS TTFI Verifier — Gate 2: xcodebuild (scheme: ${SCHEME:-auto})"
  echo "========================================"
  if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "  [FAIL] xcodebuild not found on PATH."
    exit 2
  fi
  BUILD_ARGS=()
  if [ -n "$WS_REL" ]; then
    BUILD_ARGS+=(-workspace "$PROJECT_DIR/$WS_REL")
  elif [ -n "$PROJ_REL" ]; then
    BUILD_ARGS+=(-project "$PROJECT_DIR/$PROJ_REL")
  else
    echo "  [FAIL] No .xcworkspace or .xcodeproj found in $PROJECT_DIR."
    exit 2
  fi
  BUILD_ARGS+=(-scheme "$SCHEME" -sdk iphonesimulator -configuration Debug -derivedDataPath "$DERIVED_DIR" CODE_SIGNING_ALLOWED=NO build)

  BUILD_LOG="$(mktemp)"
  if ! xcodebuild "${BUILD_ARGS[@]}" 2>&1 | tee "$BUILD_LOG"; then
    echo ""
    echo "Gate 2 FAILED — Instant Build Diagnosis:"
    if grep -qi "minimum deployment target of iOS 15.0" "$BUILD_LOG"; then
      echo "  -> Deployment target < 15.0. Raise IPHONEOS_DEPLOYMENT_TARGET to 15.0 in project & target Build Settings."
    fi
    if grep -qi "duplicate symbol" "$BUILD_LOG"; then
      echo "  -> Duplicate symbol conflict. Remove legacy CocoaPods FairBidSDK / Fyber_Marketplace_SDK when using FairBid-iOS-SPM."
    fi
    if grep -qi "No such module 'FairBidSDK'" "$BUILD_LOG"; then
      echo "  -> SPM package not linked to target. Link FairBidSDK product from https://github.com/DigitalTurbine/FairBid-iOS-SPM."
    fi
    rm -f "$BUILD_LOG"
    exit 2
  fi
  rm -f "$BUILD_LOG"
  APP_BUNDLE_PATH="$(find "$DERIVED_DIR/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name "*.app" 2>/dev/null | head -n 1 || true)"
  echo "Gate 2 PASSED. Simulator App: ${APP_BUNDLE_PATH:-found}"
fi

# --- GATE 3: LIVE iOS SIMULATOR TTFI ---
if [ "$RUN_SIM" = true ]; then
  echo ""
  echo "========================================"
  echo " FairBid iOS TTFI Verifier — Gate 3: Live iOS Simulator TTFI (${SIM_TIMEOUT}s)"
  echo "========================================"
  if ! command -v xcrun >/dev/null 2>&1; then
    echo "  [SKIP] xcrun not available."
    exit 0
  fi

  # Pick already booted iPhone simulator or boot first available iPhone simulator
  SIM_UDID="$(python3 - "$SIM_NAME" <<'PYEOF'
import json, subprocess, sys
preferred = sys.argv[1]
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"], text=True))
booted = None
first_avail = None
for runtime, devs in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for d in devs:
        if not d.get("isAvailable") or "iPhone" not in d.get("name", ""):
            continue
        if preferred and preferred.lower() in d["name"].lower():
            print(d["udid"])
            sys.exit(0)
        if d.get("state") == "Booted" and not booted:
            booted = d["udid"]
        if not first_avail:
            first_avail = d["udid"]
print(booted or first_avail or "")
PYEOF
)"

  if [ -z "$SIM_UDID" ]; then
    echo "  [SKIP] No available iOS Simulator found."
    exit 0
  fi

  echo "  Simulator UDID: $SIM_UDID | Bundle ID: ${BUNDLE_ID:-unknown}"
  xcrun simctl boot "$SIM_UDID" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true

  if [ -z "$APP_BUNDLE_PATH" ]; then
    APP_BUNDLE_PATH="$(find "$DERIVED_DIR/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name "*.app" 2>/dev/null | head -n 1 || true)"
  fi
  if [ -n "$APP_BUNDLE_PATH" ] && [ -d "$APP_BUNDLE_PATH" ]; then
    echo "  Installing App: $APP_BUNDLE_PATH"
    xcrun simctl install "$SIM_UDID" "$APP_BUNDLE_PATH"
    if [ -z "$BUNDLE_ID" ] && [ -f "$APP_BUNDLE_PATH/Info.plist" ]; then
      BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP_BUNDLE_PATH/Info.plist" 2>/dev/null || true)"
    fi
  fi

  LOG_FILE="$(mktemp)"
  python3 - "$SIM_UDID" "$BUNDLE_ID" "$SIM_TIMEOUT" "$LOG_FILE" <<'PYEOF'
import os
import select
import subprocess
import sys
import time

udid, bundle_id, timeout_s, log_path = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]

proc = subprocess.Popen(
    [
        "xcrun", "simctl", "spawn", udid, "log", "stream",
        "--level", "debug",
        "--style", "compact",
        "--predicate", 'subsystem == "com.fyber.fairbid"',
    ],
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
)

# Allow log stream to attach, then relaunch app cleanly
time.sleep(0.8)
if bundle_id:
    subprocess.run(["xcrun", "simctl", "terminate", udid, bundle_id], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["xcrun", "simctl", "launch", udid, bundle_id], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

start_wall = time.time()
stop_after = None
buf = b""
try:
    fd = proc.stdout.fileno()
    with open(log_path, "w", encoding="utf-8") as fh:
        while True:
            now = time.time()
            deadline = min(start_wall + timeout_s, stop_after) if stop_after else (start_wall + timeout_s)
            remaining = deadline - now
            if remaining <= 0:
                break
            ready, _, _ = select.select([fd], [], [], min(0.25, remaining))
            if not ready:
                if proc.poll() is not None:
                    break
                continue
            chunk = os.read(fd, 4096)
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                raw_line, buf = buf.split(b"\n", 1)
                line = raw_line.decode("utf-8", errors="replace") + "\n"
                fh.write(line)
                fh.flush()
                if stop_after is None and ("FIRST_IMPRESSION" in line or "FMPAdapter not found" in line):
                    stop_after = time.time() + 1.5
finally:
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except Exception:
        proc.kill()
PYEOF

  python3 - "$LOG_FILE" <<'PYEOF'
import datetime
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8", errors="ignore")
lines = text.splitlines()

TS_RE = re.compile(r"^(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\.\d+)")

def parse_ts(line):
    m = TS_RE.match(line.strip())
    if not m:
        return None
    try:
        dt = datetime.datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f")
        return dt.timestamp()
    except Exception:
        return None

def first_match(patterns):
    for ln in lines:
        for pat in patterns:
            if re.search(pat, ln):
                return parse_ts(ln), ln.strip()
    return None, None

t_start, l_start = first_match([r"SDK_START", r"FairBid SDK starting with appId"])
t_med, l_med = first_match([r"MEDIATION_STARTED", r"Mediation started successfully\."])
t_avail, l_avail = first_match([r"AD_AVAILABLE", r"Ad request completed with a fill"])
t_imp, l_imp = first_match([r"FIRST_IMPRESSION"])

def delta_ms(t0, t1):
    if t0 is None or t1 is None:
        return "n/a"
    return f"{int(round((t1 - t0) * 1000))} ms"

print("  --- iOS TTFI Scorecard ---")
print(f"  SDK Start:          {'OK' if l_start else 'NOT SEEN'}")
print(f"  Mediation Started:  {'OK (' + delta_ms(t_start, t_med) + ')' if l_med else 'NOT SEEN'}")
print(f"  First Ad Ready:     {'OK (' + delta_ms(t_start, t_avail) + ')' if l_avail else 'NOT SEEN'}")
print(f"  First Impression:   {'VERIFIED (' + delta_ms(t_start, t_imp) + ')' if l_imp else 'NOT YET OBSERVED'}")
if l_imp:
    print(f"  Impression Log:     {l_imp}")

diagnostics = [
    (r"FMPAdapter not found", "BLOCKER: FMPAdapter not found — add `-ObjC` to OTHER_LDFLAGS and verify FairBidSDK SPM product is linked."),
    (r"Objective-C category wasn't loaded", "BLOCKER: Missing `-ObjC` in OTHER_LDFLAGS."),
    (r"MEDIATION_FAILED|ERROR! FairBid Mediation's start response", "BLOCKER: FairBid mediation failed to start — check App ID, network connectivity, or TCF Purpose 1 consent."),
    (r"Ad request completed with no fill|AD_UNAVAILABLE", "INFO: NO_FILL observed — verify Bundle ID matches FairBid Console or open FairBid.presentTestSuite()."),
]
found_diag = False
for pat, msg in diagnostics:
    if re.search(pat, text, re.IGNORECASE):
        print(f"  [DIAG] {msg}")
        found_diag = True

if not l_imp and not found_diag:
    print("  [HINT] Trigger the ad action in Simulator or call FairBid.presentTestSuite() in DEBUG builds.")
PYEOF
  rm -f "$LOG_FILE"
fi
