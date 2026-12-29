#!/usr/bin/env bash
# FairBid Android Integration — Time-to-First-Impression (TTFI) Verifier
#
# Runs up to 3 verification gates:
#   Gate 1 (always): Static integration audit (imports, SDK version, Kotlin 2.1.0+,
#                    no duplicate Fyber/OM AARs, no global Fyber excludes,
#                    Activity start check, manifest permissions, AdMob crash check,
#                    NativeAdView layout/policy checks).
#   Gate 2 (--build): Compiles debug APK via ./gradlew :<module>:assembleDebug.
#   Gate 3 (--adb):   Installs & launches debug APK on connected device/emulator,
#                     enables verbose FairBidSDK logs, captures logcat, measures
#                     exact Time-to-First-Impression (ms) from SDK_START ->
#                     MEDIATION_STARTED -> AD_AVAILABLE -> FIRST_IMPRESSION (onShow),
#                     and diagnoses any runtime blocker automatically.
#
# Usage:
#   bash verify_ttfi.sh [PROJECT_DIR] [--build] [--adb] [--timeout=25] [--package=com.example.app]

set -euo pipefail

PROJECT_DIR="."
RUN_BUILD=false
RUN_ADB=false
ADB_TIMEOUT=25
APP_PACKAGE=""

for arg in "$@"; do
  case "$arg" in
    --build) RUN_BUILD=true ;;
    --adb) RUN_ADB=true; RUN_BUILD=true ;;
    --adb-only) RUN_ADB=true ;;
    --timeout=*) ADB_TIMEOUT="${arg#*=}" ;;
    --package=*) APP_PACKAGE="${arg#*=}" ;;
    -h|--help)
      echo "Usage: bash verify_ttfi.sh [PROJECT_DIR] [--build] [--adb] [--adb-only] [--timeout=25] [--package=PKG]"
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
  echo "Error: python3 is required for verify_ttfi.sh" >&2
  exit 1
fi

# --- GATE 1: STATIC AUDIT ---
echo "========================================"
echo " FairBid TTFI Verifier — Gate 1: Static Audit"
echo "========================================"

META_FILE="$(mktemp)"
python3 - "$PROJECT_DIR" "$META_FILE" <<'PYEOF'
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(sys.argv[1]).resolve()
meta_out = Path(sys.argv[2])

def read_text(p: Path) -> str:
    try:
        return p.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return ""

# Locate app module
app_dir = root / "app"
if not app_dir.is_dir():
    for sub in sorted(root.iterdir()):
        if sub.is_dir() and not sub.name.startswith("."):
            for gf in ("build.gradle.kts", "build.gradle"):
                if (sub / gf).is_file() and "application" in read_text(sub / gf):
                    app_dir = sub
                    break
            if app_dir != root / "app":
                break
if not app_dir.is_dir():
    app_dir = root

module_name = app_dir.name if app_dir != root else "app"
app_gradle = next((app_dir / f for f in ("build.gradle.kts", "build.gradle") if (app_dir / f).is_file()), None)
root_gradle = next((root / f for f in ("build.gradle.kts", "build.gradle") if (root / f).is_file()), None)
settings_gradle = next((root / f for f in ("settings.gradle.kts", "settings.gradle") if (root / f).is_file()), None)
toml_file = root / "gradle" / "libs.versions.toml"
manifest_file = app_dir / "src" / "main" / "AndroidManifest.xml"

build_txt = "\n".join(read_text(f) for f in (root_gradle, settings_gradle, app_gradle, toml_file) if f and f.is_file())
app_gradle_txt = read_text(app_gradle) if app_gradle else ""
manifest_txt = read_text(manifest_file) if manifest_file.is_file() else ""

src_main = app_dir / "src" / "main"
code_files = list(src_main.rglob("*.kt")) + list(src_main.rglob("*.java")) if src_main.is_dir() else []
layout_files = list((src_main / "res").rglob("layout*/*.xml")) if (src_main / "res").is_dir() else []

all_code = "\n".join(read_text(f) for f in code_files)
all_layouts = "\n".join(read_text(f) for f in layout_files)

fails = []
warns = []
passes = []

# 1. FairBid SDK dependency or plugin
fb_dep = re.search(r"com\.fyber:fairbid-sdk:([0-9]+\.[0-9]+\.[0-9]+)", build_txt)
fb_plugin = re.search(r"com\.fyber\.fairbid-sdk-plugin[^0-9]*([0-9]+\.[0-9]+\.[0-9]+)?", build_txt)
if fb_dep or fb_plugin:
    ver = (fb_dep.group(1) if fb_dep else None) or (fb_plugin.group(1) if fb_plugin else "present")
    passes.append(f"FairBid SDK/plugin configured (version: {ver})")
    if re.match(r"^[0-9]+\.[0-9]+\.[0-9]+$", ver):
        parts = tuple(int(x) for x in ver.split("."))
        if parts < (3, 68, 0):
            warns.append(f"FairBid SDK version {ver} < 3.68.1 (upgrade to 3.68.1+ for latest fixes & Native Ads)")
else:
    fails.append("Missing FairBid SDK dependency (`com.fyber:fairbid-sdk:3.68.1`) or plugin (`com.fyber.fairbid-sdk-plugin`).")

# 2. Kotlin version check
kt_files = [f for f in code_files if f.suffix == ".kt"]
if kt_files:
    km = re.search(r"(?:kotlin-gradle-plugin:|org\.jetbrains\.kotlin\.android['\"]?\s*\)?\s*version\s*['\"]|kotlin\s*=\s*['\"])([0-9]+\.[0-9]+\.[0-9]+)", build_txt)
    if km:
        kparts = tuple(int(x) for x in km.group(1).split("."))
        if kparts < (2, 1, 0):
            fails.append(f"Kotlin {km.group(1)} < 2.1.0 — FairBid 3.68.1 requires Kotlin 2.1.0+.")
        else:
            passes.append(f"Kotlin version OK ({km.group(1)})")

# 3. Duplicate Fyber/OM AARs and global exclude trap
conflicting_aars = [
    str(a.relative_to(root)) for a in app_dir.rglob("*.aar")
    if any(k in a.name.lower() for k in ("fyber-marketplace", "marketplace-sdk", "omsdk", "om-sdk"))
]
if conflicting_aars:
    fails.append(f"Duplicate local Fyber/OM AARs still present: {', '.join(conflicting_aars)} (causes DuplicateClass / InjectionStatus crash)")
if re.search(r"exclude\s*\([^)]*(marketplace-sdk|om-sdk)", app_gradle_txt):
    fails.append("Global exclusion of marketplace-sdk / om-sdk detected — breaks InjectionStatus reflection at runtime!")

# 4. Hallucinated / wrong package imports or methods
bad_patterns = [
    (r"com\.fyber\.fairbid\.sdk\.FairBid", "Wrong package `com.fyber.fairbid.sdk.FairBid` — must be `com.fyber.FairBid`"),
    (r"\bFairBid\.FairBidListener\b", "Wrong nested reference `FairBid.FairBidListener` — import `com.fyber.fairbid.ads.FairBidListener` directly"),
    (r"\bNative\.show\s*\(", "Non-existent `Native.show(...)` — bind `NativeAd` to `NativeAdView.setNativeAd(nativeAd)` instead"),
    (r"\bNative\.getAdView\s*\(", "Non-existent `Native.getAdView(...)`"),
    (r"\bNative\.isAvailable\s*\(", "Non-existent `Native.isAvailable(...)`"),
    (r"\bNative\.destroy\s*\(", "Non-existent `Native.destroy(...)` — call `nativeAdView.destroy()` or `nativeAd.destroy()`"),
    (r"\bNativeOptions\b", "Non-existent `NativeOptions`"),
]
bad_found = False
for pat, msg in bad_patterns:
    if re.search(pat, all_code):
        fails.append(msg)
        bad_found = True
if not bad_found:
    passes.append("No hallucinated FairBid packages or non-existent Native methods found")

# 5. FairBid.start() check & Activity vs Application check
start_files = []
for f in code_files:
    txt = read_text(f)
    if re.search(r"FairBid\.(?:start|configureForAppId)\s*\(", txt):
        start_files.append((f, txt))

if not start_files:
    fails.append("No `FairBid.start(...)` or `FairBid.configureForAppId(...).start(...)` call found in source.")
else:
    called_in_application_only = all(
        re.search(r":\s*(?:android\.app\.)?Application\b|extends\s+(?:android\.app\.)?Application\b", txt)
        and not re.search(r"Activity\b", txt)
        for _, txt in start_files
    )
    if called_in_application_only:
        warns.append("`FairBid.start()` appears only in an `Application` subclass — prefer calling `start(activity)` in the launcher `Activity.onCreate()` so FairBid immediately holds an active Activity for ad display.")
    else:
        passes.append(f"FairBid initialization found in {', '.join(str(f.relative_to(root)) for f, _ in start_files)}")

    if "YOUR_APP_ID_HERE" in all_code:
        warns.append("Placeholder `YOUR_APP_ID_HERE` is still in source — replace with your FairBid Console App ID before testing live demand.")

# 6. Manifest checks
if manifest_file.is_file():
    if re.search(r"android\.permission\.(?:INTERNET|ACCESS_NETWORK_STATE)[^>]*tools:node=\"remove\"", manifest_txt):
        fails.append("AndroidManifest.xml explicitly removes INTERNET or ACCESS_NETWORK_STATE via tools:node=\"remove\" — FairBid will refuse to start.")
    elif "android.permission.INTERNET" in manifest_txt and "android.permission.ACCESS_NETWORK_STATE" in manifest_txt:
        passes.append("Required manifest permissions (INTERNET, ACCESS_NETWORK_STATE) explicitly declared")
    else:
        warns.append("INTERNET and/or ACCESS_NETWORK_STATE not explicitly declared in app AndroidManifest.xml (merged automatically by FairBid AAR, but declaring them explicitly is recommended).")
    if re.search(r"ca-app-pub-x+~y+", manifest_txt, re.IGNORECASE):
        fails.append("Unreplaced AdMob placeholder `ca-app-pub-xxx~yyy` in AndroidManifest.xml — crashes app at launch! Use real ID or Google test ID `ca-app-pub-3940256099942544~3347511713` for TTFI testing.")
else:
    warns.append("AndroidManifest.xml not found at expected path.")

# 7. Native ad layout checks (only if Native is used)
if "NativeAdView" in all_code or "Native.request" in all_code:
    if "com.fyber.fairbid.ads.nativead.NativeAdView" in all_layouts or "NativeAdView(" in all_code:
        passes.append("NativeAdView detected")
    else:
        fails.append("`Native.request` used without `<com.fyber.fairbid.ads.nativead.NativeAdView>` layout or view.")
    if "adChoicesView" not in all_code:
        fails.append("Native integration missing mandatory `adChoicesView` binding.")
    if "adListener" not in all_code:
        warns.append("Native integration does not attach `nativeAd.adListener` (needed for `onShow` impression verification).")
    if "setNativeAd(" not in all_code:
        fails.append("Native integration missing `adView.setNativeAd(nativeAd)`.")

# 8. TTFI observability marker check
if "FairBidTTFI" in all_code:
    passes.append("Structured `FairBidTTFI` telemetry markers wired")
else:
    warns.append("No `FairBidTTFI` log markers found (live ADB TTFI script will fall back to raw `FairBidSDK` logs).")

# Output human-readable summary to stdout and machine metadata to META_FILE
for p in passes:
    print(f"  [PASS] {p}")
for w in warns:
    print(f"  [WARN] {w}")
for fl in fails:
    print(f"  [FAIL] {fl}")

app_id_match = re.search(r'applicationId\s*=?\s*["\']([^"\']+)["\']', app_gradle_txt)
ns_match = re.search(r'namespace\s*=?\s*["\']([^"\']+)["\']', app_gradle_txt)
pkg = app_id_match.group(1) if app_id_match else ""
ns = ns_match.group(1) if ns_match else ""
launcher_act = ""
if manifest_file.is_file():
    try:
        mtree = ET.parse(manifest_file)
        mroot = mtree.getroot()
        ANDR = "{http://schemas.android.com/apk/res/android}"
        manifest_pkg = mroot.attrib.get("package", "")
        if not ns:
            ns = manifest_pkg
        if not pkg:
            pkg = ns
        app_el = mroot.find("application")
        if app_el is not None:
            for act in app_el.findall("activity") + app_el.findall("activity-alias"):
                for inf in act.findall("intent-filter"):
                    actions = [a.attrib.get(f"{ANDR}name", "") for a in inf.findall("action")]
                    cats = [c.attrib.get(f"{ANDR}name", "") for c in inf.findall("category")]
                    if "android.intent.action.MAIN" in actions and "android.intent.category.LAUNCHER" in cats:
                        launcher_act = act.attrib.get(f"{ANDR}name") or act.attrib.get(f"{ANDR}targetActivity") or ""
                        break
                if launcher_act:
                    break
    except Exception:
        pass
# Relative android:name=".MainActivity" resolves against Gradle namespace (or manifest package), NOT applicationId
if launcher_act.startswith(".") and ns:
    launcher_act = ns + launcher_act
meta_out.write_text(f"{module_name}|{pkg}|{launcher_act}|{len(fails)}|{len(warns)}\n", encoding="utf-8")
PYEOF

STATIC_META="$(cat "$META_FILE")"
rm -f "$META_FILE"

IFS='|' read -r APP_MODULE DETECTED_PKG LAUNCHER_ACTIVITY STATIC_FAILS STATIC_WARNS <<< "$STATIC_META"
if [ -z "$APP_PACKAGE" ]; then
  APP_PACKAGE="$DETECTED_PKG"
fi

if [ "$STATIC_FAILS" -gt 0 ]; then
  echo ""
  echo "Gate 1 FAILED with $STATIC_FAILS blocker(s). Fix above [FAIL] items before proceeding."
  exit 1
fi
echo "Gate 1 PASSED ($STATIC_WARNS warning(s))."

# --- GATE 2: GRADLE BUILD ---
APK_PATH=""
if [ "$RUN_BUILD" = true ]; then
  echo ""
  echo "========================================"
  echo " FairBid TTFI Verifier — Gate 2: Gradle Build (:$APP_MODULE:assembleDebug)"
  echo "========================================"
  if [ ! -x "$PROJECT_DIR/gradlew" ]; then
    echo "  [FAIL] $PROJECT_DIR/gradlew not found or not executable."
    exit 2
  fi
  # Auto-detect Android Studio JBR on macOS if JAVA_HOME is unset and java is unavailable
  if [ -z "${JAVA_HOME:-}" ] && ! java -version >/dev/null 2>&1; then
    for cand in \
      "/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
      /Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home \
      /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home; do
      if [ -d "$cand" ]; then
        export JAVA_HOME="$cand"
        echo "  Auto-detected JAVA_HOME=$JAVA_HOME"
        break
      fi
    done
  fi
  BUILD_LOG="$(mktemp)"
  if ! (cd "$PROJECT_DIR" && ./gradlew ":${APP_MODULE}:assembleDebug" --no-daemon --no-configuration-cache) 2>&1 | tee "$BUILD_LOG"; then
    echo ""
    echo "Gate 2 FAILED — Instant Build Diagnosis:"
    if grep -qi "Manifest merger failed" "$BUILD_LOG"; then
      echo "  -> Manifest merger conflict detected. Add suggested tools:replace / tools:node to $APP_MODULE/src/main/AndroidManifest.xml."
    fi
    if grep -qi "Duplicate class" "$BUILD_LOG"; then
      echo "  -> Duplicate class conflict detected. Remove duplicate local fyber-marketplace/omsdk AARs in $APP_MODULE/libs/."
    fi
    if grep -qi "compiled with an incompatible version of Kotlin\|metadata version is" "$BUILD_LOG"; then
      echo "  -> Kotlin version mismatch. Upgrade Kotlin plugin in root build.gradle/settings.gradle directly to 2.1.0."
    fi
    if grep -qi "uses-sdk:minSdkVersion" "$BUILD_LOG"; then
      echo "  -> minSdk conflict. Raise minSdk to 23+ in $APP_MODULE/build.gradle(.kts) or add <uses-sdk tools:overrideLibrary=\"...\" />."
    fi
    if grep -qi "OutOfMemoryError\|Java heap space\|GC overhead limit" "$BUILD_LOG"; then
      echo "  -> Gradle JVM ran out of heap memory during dexing/injection. Add an uncommented 'org.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8' to root gradle.properties and retry."
    fi
    if grep -qi "Timeout waiting to lock execution history cache" "$BUILD_LOG"; then
      echo "  -> Another or stale Gradle daemon holds executionHistory.lock. Run './gradlew --stop' (or kill the owner PID) and retry."
    fi
    rm -f "$BUILD_LOG"
    exit 2
  fi
  rm -f "$BUILD_LOG"
  APK_PATH="$(find "$PROJECT_DIR/$APP_MODULE/build/outputs/apk/debug" -name "*.apk" 2>/dev/null | head -n 1 || true)"
  echo "Gate 2 PASSED. Debug APK: ${APK_PATH:-found}"
fi

# --- GATE 3: LIVE ADB TIME-TO-FIRST-IMPRESSION ---
if [ "$RUN_ADB" = true ]; then
  echo ""
  echo "========================================"
  echo " FairBid TTFI Verifier — Gate 3: Live ADB TTFI (${ADB_TIMEOUT}s)"
  echo "========================================"
  if ! command -v adb >/dev/null 2>&1; then
    for cand in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
      if [ -n "$cand" ] && [ -x "$cand/platform-tools/adb" ]; then
        export PATH="$cand/platform-tools:$PATH"
        break
      fi
    done
  fi
  if ! command -v adb >/dev/null 2>&1; then
    echo "  [SKIP] adb not installed on PATH."
    exit 0
  fi
  DEVICE_ID="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
  if [ -z "$DEVICE_ID" ]; then
    echo "  [SKIP] No connected Android device or emulator found via 'adb devices'."
    exit 0
  fi
  echo "  Device: $DEVICE_ID | Package: ${APP_PACKAGE:-unknown}"

  if [ -z "$APK_PATH" ]; then
    APK_PATH="$(find "$PROJECT_DIR/$APP_MODULE/build/outputs/apk/debug" -name "*.apk" 2>/dev/null | head -n 1 || true)"
  fi
  if [ -n "$APK_PATH" ] && [ -f "$APK_PATH" ]; then
    echo "  Installing APK: $APK_PATH"
    adb -s "$DEVICE_ID" install -r -t "$APK_PATH" >/dev/null
  fi

  # Wait briefly if emulator just started booting
  BOOT_OK="$(adb -s "$DEVICE_ID" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
  if [ "$BOOT_OK" != "1" ]; then
    echo "  Waiting for device boot completion..."
    adb -s "$DEVICE_ID" wait-for-device >/dev/null 2>&1 || true
    for _ in $(seq 1 30); do
      [ "$(adb -s "$DEVICE_ID" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
      sleep 1
    done
  fi

  # Force FairBidSDK verbose logging
  adb -s "$DEVICE_ID" shell setprop log.tag.FairBid VERBOSE || true
  adb -s "$DEVICE_ID" logcat -c || true

  if [ -n "$APP_PACKAGE" ]; then
    adb -s "$DEVICE_ID" shell am force-stop "$APP_PACKAGE" >/dev/null 2>&1 || true
    if [ -n "$LAUNCHER_ACTIVITY" ]; then
      echo "  Launching ${APP_PACKAGE}/${LAUNCHER_ACTIVITY} ..."
      LAUNCH_OUT="$(adb -s "$DEVICE_ID" shell am start -W -n "${APP_PACKAGE}/${LAUNCHER_ACTIVITY}" 2>&1 || true)"
      if echo "$LAUNCH_OUT" | grep -qiE "Error|does not exist|Exception"; then
        echo "  Direct Activity launch failed; falling back to LAUNCHER intent for $APP_PACKAGE ..."
        adb -s "$DEVICE_ID" shell monkey -p "$APP_PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
      fi
    else
      echo "  Launching $APP_PACKAGE ..."
      adb -s "$DEVICE_ID" shell monkey -p "$APP_PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
    fi
  fi

  LOG_FILE="$(mktemp)"
  python3 - "$DEVICE_ID" "$ADB_TIMEOUT" "$LOG_FILE" <<'PYEOF'
import os
import select
import subprocess
import sys
import time

device = sys.argv[1]
timeout_s = int(sys.argv[2])
log_path = sys.argv[3]

proc = subprocess.Popen(
    ["adb", "-s", device, "logcat", "-v", "epoch", "FairBidTTFI:V", "FairBidSDK:V", "AndroidRuntime:E", "*:S"],
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
)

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
                if stop_after is None and ("FIRST_IMPRESSION" in line or "FATAL EXCEPTION" in line):
                    stop_after = time.time() + 1.5
finally:
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except Exception:
        proc.kill()
PYEOF

  python3 - "$LOG_FILE" <<'PYEOF'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8", errors="ignore")
lines = text.splitlines()

def first_ts(patterns):
    for ln in lines:
        for pat in patterns:
            if re.search(pat, ln):
                m = re.match(r"^\s*([0-9]+\.[0-9]+)", ln)
                return (float(m.group(1)) if m else None), ln.strip()
    return None, None

t_start, l_start = first_ts([r"FairBidTTFI.*SDK_START", r"FairBidSDK.*SDK has been started", r"FairBidSDK.*Start options"])
t_med, l_med = first_ts([r"FairBidTTFI.*MEDIATION_STARTED", r"FairBidSDK.*transitioning from \[STARTING\] to \[STARTED\]"])
t_avail, l_avail = first_ts([r"FairBidTTFI.*AD_AVAILABLE", r"FairBidTTFI.*AD_LOAD"])
t_imp, l_imp = first_ts([r"FairBidTTFI.*FIRST_IMPRESSION", r"FairBidSDK.*Impression.*tracked"])

def delta_ms(t0, t1):
    if t0 is None or t1 is None:
        return "n/a"
    return f"{int(round((t1 - t0) * 1000))} ms"

print("  --- TTFI Scorecard ---")
print(f"  SDK Start:          {'OK' if l_start else 'NOT SEEN'}")
print(f"  Mediation Started:  {'OK (' + delta_ms(t_start, t_med) + ')' if l_med else 'NOT SEEN'}")
print(f"  First Ad Ready:     {'OK (' + delta_ms(t_start, t_avail) + ')' if l_avail else 'NOT SEEN'}")
print(f"  First Impression:   {'VERIFIED (' + delta_ms(t_start, t_imp) + ')' if l_imp else 'NOT YET OBSERVED'}")
if l_imp:
    print(f"  Impression Log:     {l_imp}")

# Diagnostics
diagnostics = [
    (r"TCF Purpose 1", "BLOCKER: TCF Purpose 1 consent missing — SDK disabled for session."),
    (r"ClassNotFoundException.*InjectionStatus", "BLOCKER: Missing InjectionStatus — apply com.fyber.fairbid-sdk-plugin or remove duplicate Fyber AARs."),
    (r"NoSuchFieldException", "BLOCKER: Partial InjectionStatus reflection crash — remove global marketplace-sdk/om-sdk exclusions."),
    (r"Invalid application ID|The Google Mobile Ads SDK was initialized incorrectly", "BLOCKER: Invalid AdMob APPLICATION_ID in AndroidManifest.xml."),
    (r"FairBid needs to be started", "BLOCKER: FairBid.start() was not called before ad request."),
    (r"INTENTIONALLY_DISABLED|encountered a runtime exception", "BLOCKER: FairBid SDK entered INTENTIONALLY_DISABLED state."),
    (r"NO_FILL", "INFO: NO_FILL observed — verify bundle ID matches FairBid console, check Test Suite, or verify placement is active."),
    (r"BAD_CREDENTIALS", "BLOCKER: BAD_CREDENTIALS — verify FairBid App ID and placement IDs match the console."),
    (r"FATAL EXCEPTION", "BLOCKER: App crashed at runtime — inspect AndroidRuntime trace."),
]
found_diag = False
for pat, msg in diagnostics:
    if re.search(pat, text, re.IGNORECASE):
        print(f"  [DIAG] {msg}")
        found_diag = True

if not l_imp and not found_diag:
    print("  [HINT] If only Interstitial/Rewarded/Native were wired behind a button or scroll, trigger the ad action on device or open FairBid.showTestSuite(activity).")
PYEOF
  rm -f "$LOG_FILE"
fi
