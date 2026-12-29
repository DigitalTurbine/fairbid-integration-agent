#!/usr/bin/env bash
# FairBid Android Integration — Deterministic Pre-Flight Scanner
# Scans an Android project in <1s before the agent modifies any file.
# Detects build DSL, SDK/Kotlin/AGP versions, applicationId, UI stack,
# launcher Activity, existing mediation / AAR conflicts, and ADB availability.
#
# Usage: bash preflight.sh [PROJECT_DIR] [--json]

set -euo pipefail

PROJECT_DIR="${1:-.}"
FORMAT="markdown"
for arg in "$@"; do
  case "$arg" in
    --json) FORMAT="json" ;;
    --markdown|--md) FORMAT="markdown" ;;
    -h|--help)
      echo "Usage: bash preflight.sh [PROJECT_DIR] [--json|--markdown]"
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
  echo "Error: python3 is required for preflight.sh" >&2
  exit 1
fi

python3 - "$PROJECT_DIR" "$FORMAT" <<'PYEOF'
import json
import os
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(sys.argv[1]).resolve()
fmt = sys.argv[2]

def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return ""

def find_app_module(project_root: Path) -> Path:
    candidates = []
    for sub in sorted(project_root.iterdir()):
        if not sub.is_dir() or sub.name.startswith(".") or sub.name in {"build", "gradle", "scripts", "docs"}:
            continue
        for gf in ("build.gradle.kts", "build.gradle"):
            p = sub / gf
            if p.is_file():
                txt = read_text(p)
                if "com.android.application" in txt or "android.application" in txt or "alias(libs.plugins.android.application)" in txt:
                    candidates.append(sub)
    if candidates:
        for preferred in ("app", "android", "mobile"):
            for c in candidates:
                if c.name == preferred:
                    return c
        return candidates[0]
    for fallback in ("app", "android"):
        if (project_root / fallback).is_dir():
            return project_root / fallback
    return project_root

app_dir = find_app_module(root)
app_module_name = app_dir.name if app_dir != root else "app"

root_gradle = next((root / f for f in ("build.gradle.kts", "build.gradle") if (root / f).is_file()), None)
settings_gradle = next((root / f for f in ("settings.gradle.kts", "settings.gradle") if (root / f).is_file()), None)
app_gradle = next((app_dir / f for f in ("build.gradle.kts", "build.gradle") if (app_dir / f).is_file()), None)
version_catalog = root / "gradle" / "libs.versions.toml"
wrapper_props = root / "gradle" / "wrapper" / "gradle-wrapper.properties"
gradle_props = root / "gradle.properties"
manifest_file = app_dir / "src" / "main" / "AndroidManifest.xml"
proguard_file = next((app_dir / f for f in ("proguard-rules.pro", "proguard-rules.txt", "proguard-project.txt") if (app_dir / f).is_file()), None)

root_gradle_txt = read_text(root_gradle) if root_gradle else ""
settings_txt = read_text(settings_gradle) if settings_gradle else ""
app_gradle_txt = read_text(app_gradle) if app_gradle else ""
toml_txt = read_text(version_catalog) if version_catalog.is_file() else ""
wrapper_txt = read_text(wrapper_props) if wrapper_props.is_file() else ""
gradle_props_txt = read_text(gradle_props) if gradle_props.is_file() else ""
manifest_txt = read_text(manifest_file) if manifest_file.is_file() else ""

dsl = "kts" if (app_gradle and app_gradle.name.endswith(".kts")) or (root_gradle and root_gradle.name.endswith(".kts")) else "groovy"
uses_version_catalog = version_catalog.is_file()

def extract_first(patterns, text):
    for pat in patterns:
        m = re.search(pat, text)
        if m:
            return m.group(1)
    return None

gradle_ver = extract_first([r"gradle-([0-9]+\.[0-9]+(?:\.[0-9]+)?)-"], wrapper_txt)
agp_ver = extract_first([
    r"com\.android\.tools\.build:gradle:([0-9]+\.[0-9]+\.[0-9]+[^\s'\"]*)",
    r'id\s*\(\s*"com\.android\.application"\s*\)\s*version\s*"([^"]+)"',
    r"id\s+['\"]com\.android\.application['\"]\s+version\s+['\"]([^'\"]+)['\"]",
    r'agp\s*=\s*"([^"]+)"',
    r'androidGradlePlugin\s*=\s*"([^"]+)"',
], root_gradle_txt + "\n" + settings_txt + "\n" + toml_txt)

kotlin_ver = extract_first([
    r"org\.jetbrains\.kotlin:kotlin-gradle-plugin:([0-9]+\.[0-9]+\.[0-9]+[^\s'\"]*)",
    r'id\s*\(\s*"org\.jetbrains\.kotlin\.android"\s*\)\s*version\s*"([^"]+)"',
    r"id\s+['\"]org\.jetbrains\.kotlin\.android['\"]\s+version\s+['\"]([^'\"]+)['\"]",
    r'id\s*\(\s*"org\.jetbrains\.kotlin\.plugin\.compose"\s*\)\s*version\s*"([^"]+)"',
    r"id\s+['\"]org\.jetbrains\.kotlin\.plugin\.compose['\"]\s+version\s+['\"]([^'\"]+)['\"]",
    r'kotlin\s*=\s*["\']([^"\']+)["\']',
    r'(?:ext\.)?kotlinVersion\s*=\s*["\']([^"\']+)["\']',
    r"(?:ext\.)?kotlin_version\s*=\s*['\"]([^'\"]+)['\"]",
], root_gradle_txt + "\n" + settings_txt + "\n" + toml_txt)

min_sdk = extract_first([r"minSdk(?:Version)?\s*(?:=|\()?\s*([0-9]+)"], app_gradle_txt)
compile_sdk = extract_first([
    r"compileSdk(?:Version)?\s*(?:=|\()?\s*([0-9]+)",
    r"compileSdk\s*\{[^}]*release\(\s*([0-9]+)\s*\)",
], app_gradle_txt)
target_sdk = extract_first([r"targetSdk(?:Version)?\s*(?:=|\()?\s*([0-9]+)"], app_gradle_txt)
application_id = extract_first([r'applicationId\s*=?\s*["\']([^"\']+)["\']'], app_gradle_txt)
namespace = extract_first([r'namespace\s*=?\s*["\']([^"\']+)["\']'], app_gradle_txt)

# Parse AndroidManifest.xml
manifest_package = None
launcher_activity = None
application_class = None
has_internet_perm = False
has_network_state_perm = False
has_tools_ns = "xmlns:tools" in manifest_txt
has_admob_app_id = "com.google.android.gms.ads.APPLICATION_ID" in manifest_txt

if manifest_file.is_file():
    try:
        tree = ET.parse(manifest_file)
        mroot = tree.getroot()
        ANDR = "{http://schemas.android.com/apk/res/android}"
        manifest_package = mroot.attrib.get("package")
        for up in mroot.findall("uses-permission"):
            pname = up.attrib.get(f"{ANDR}name", "")
            if pname == "android.permission.INTERNET":
                has_internet_perm = True
            elif pname == "android.permission.ACCESS_NETWORK_STATE":
                has_network_state_perm = True
        app_el = mroot.find("application")
        if app_el is not None:
            application_class = app_el.attrib.get(f"{ANDR}name")
            for act in app_el.findall("activity") + app_el.findall("activity-alias"):
                for intent_filter in act.findall("intent-filter"):
                    actions = [a.attrib.get(f"{ANDR}name", "") for a in intent_filter.findall("action")]
                    cats = [c.attrib.get(f"{ANDR}name", "") for c in intent_filter.findall("category")]
                    if "android.intent.action.MAIN" in actions and "android.intent.category.LAUNCHER" in cats:
                        launcher_activity = act.attrib.get(f"{ANDR}name") or act.attrib.get(f"{ANDR}targetActivity")
                        break
                if launcher_activity:
                    break
    except Exception:
        pass

if not application_id:
    application_id = namespace or manifest_package

# Detect language and UI framework
src_main = app_dir / "src" / "main"
kt_files = list(src_main.rglob("*.kt")) if src_main.is_dir() else []
java_files = list(src_main.rglob("*.java")) if src_main.is_dir() else []
layout_files = list((src_main / "res").rglob("layout*/*.xml")) if (src_main / "res").is_dir() else []

primary_language = "kotlin" if len(kt_files) >= len(java_files) and len(kt_files) > 0 else ("java" if java_files else "unknown")

uses_compose = (
    "compose = true" in app_gradle_txt
    or "compose true" in app_gradle_txt
    or "androidx.compose" in app_gradle_txt
    or "androidx.compose" in toml_txt
    or "org.jetbrains.kotlin.plugin.compose" in (app_gradle_txt + root_gradle_txt + toml_txt)
)
uses_webview = any("WebView" in read_text(f) for f in (kt_files + java_files)[:40])
uses_recyclerview = (
    "recyclerview" in (app_gradle_txt + toml_txt).lower()
    or any("RecyclerView" in read_text(f) for f in (kt_files + java_files)[:40])
)

if uses_compose and layout_files:
    ui_stack = "hybrid-compose-xml"
elif uses_compose:
    ui_stack = "jetpack-compose"
elif uses_webview:
    ui_stack = "xml-webview"
else:
    ui_stack = "xml-views"

# Scan for existing ad SDKs, FairBid, and conflicting local AARs
all_build_text = "\n".join([root_gradle_txt, settings_txt, app_gradle_txt, toml_txt])
existing_sdks = []
sdk_signatures = [
    ("FairBid SDK", r"com\.fyber:fairbid-sdk:([^\s'\"\)]+)"),
    ("FairBid Gradle Plugin", r"com\.fyber\.fairbid-sdk-plugin"),
    ("AppLovin MAX", r"com\.applovin:applovin-sdk"),
    ("AppLovin Fyber Adapter", r"com\.applovin\.mediation:fyber-adapter"),
    ("Google AdMob / GMA", r"com\.google\.android\.gms:play-services-ads(?!-identifier)"),
    ("GMA NextGen", r"com\.google\.android\.libraries\.ads\.mobile\.sdk"),
    ("IronSource / LevelPlay", r"com\.ironsource\.sdk:mediationsdk|com\.unity3d\.ads-mediation:mediation-sdk"),
    ("CloudX SDK", r"io\.cloudx:sdk"),
    ("Meta Audience Network", r"com\.facebook\.android:audience-network-sdk"),
    ("Pangle", r"com\.pangle\.global:pag-sdk"),
    ("InMobi", r"com\.inmobi\.monetization:inmobi-ads"),
    ("Mintegral", r"com\.mbridge\.msdk"),
    ("Liftoff / Vungle", r"com\.vungle:vungle-ads"),
    ("Unity Ads", r"com\.unity3d\.ads:unity-ads"),
    ("Verve HyBid", r"net\.pubnative:hybid\.sdk"),
    ("Chartboost", r"com\.chartboost:chartboost-sdk"),
    ("Ogury", r"co\.ogury:ogury-sdk"),
    ("DT Exchange / Marketplace", r"com\.fyber:marketplace-sdk"),
]
for label, pat in sdk_signatures:
    if re.search(pat, all_build_text):
        existing_sdks.append(label)

local_aars = []
conflicting_aars = []
for aar in sorted(app_dir.rglob("*.aar")):
    rel = str(aar.relative_to(root))
    local_aars.append(rel)
    low = aar.name.lower()
    if any(k in low for k in ("fyber-marketplace", "marketplace-sdk", "omsdk", "om-sdk", "fairbid")):
        conflicting_aars.append(rel)

has_global_fyber_exclude = bool(re.search(r"exclude\s*\([^)]*(marketplace-sdk|om-sdk|com\.fyber)", app_gradle_txt))
uses_jcenter = "jcenter()" in (root_gradle_txt + settings_txt)
uses_kotlin_ext = "kotlin-android-extensions" in app_gradle_txt

# Check uncommented org.gradle.jvmargs heap size & configuration-cache in root gradle.properties
gradle_xmx_mb = None
has_config_cache = False
for raw_line in gradle_props_txt.splitlines():
    stripped = raw_line.strip()
    if not stripped or stripped.startswith("#") or stripped.startswith("!"):
        continue
    if re.match(r"^org\.gradle\.jvmargs\s*=", stripped):
        xm = re.search(r"-Xmx([0-9]+)\s*([mMgG])", stripped)
        if xm:
            val = int(xm.group(1))
            gradle_xmx_mb = val * 1024 if xm.group(2).lower() == "g" else val
    if re.match(r"^org\.gradle\.configuration-cache\s*=\s*true\b", stripped, re.IGNORECASE):
        has_config_cache = True

# Check version gates
def parse_semver(v):
    if not v:
        return None
    m = re.match(r"([0-9]+)\.([0-9]+)(?:\.([0-9]+))?", v)
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))

blockers = []
warnings = []

k_sv = parse_semver(kotlin_ver)
if primary_language == "kotlin" and k_sv and k_sv < (2, 1, 0):
    blockers.append(f"Kotlin {kotlin_ver} < 2.1.0 (FairBid 3.68.1 requires Kotlin >= 2.1.0; upgrade directly to 2.1.0 in one shot)")

if min_sdk and int(min_sdk) < 23:
    warnings.append(f"minSdk={min_sdk} < 23 (FairBid 3.68.1 Native Ads & modern TPNs require minSdk >= 23)")

if conflicting_aars:
    blockers.append(
        "CRITICAL DUPLICATE AAR CONFLICT: Local Fyber/OM AAR(s) found "
        f"({', '.join(conflicting_aars)}). FairBid bundles DT Exchange & OM SDK; "
        "remove these duplicate AARs instead of globally excluding marketplace-sdk/om-sdk (which breaks InjectionStatus)."
    )

competing_mediations = [s for s in existing_sdks if s in {"AppLovin MAX", "AppLovin Fyber Adapter", "IronSource / LevelPlay", "CloudX SDK"}]
if competing_mediations:
    blockers.append(
        f"EXISTING MEDIATION DETECTED ({', '.join(competing_mediations)}): "
        "For fastest Time-to-First-Impression and zero runtime conflicts, migrate/remove competing mediation "
        "or follow strict isolation rules in references/setup-and-gradle.md before adding FairBid."
    )

if has_global_fyber_exclude:
    blockers.append("Global Gradle exclude for com.fyber/marketplace-sdk/om-sdk found — remove it to prevent InjectionStatus NoSuchFieldException crashes.")

if uses_jcenter:
    warnings.append("Deprecated jcenter() repository detected — replace with mavenCentral().")
if uses_kotlin_ext:
    warnings.append("Deprecated kotlin-android-extensions plugin detected — remove when upgrading to Kotlin 2.1.0 / AGP 8.x.")
if gradle_xmx_mb is None or gradle_xmx_mb < 2048:
    heap_desc = f"{gradle_xmx_mb}m" if gradle_xmx_mb is not None else "unset/commented (default 512m)"
    warnings.append(
        f"Gradle JVM heap is {heap_desc} (< 2048m). FairBid Gradle plugin + multiple TPNs can hit "
        "OutOfMemoryError during dexing — set an uncommented `org.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8` in root gradle.properties."
    )

if has_config_cache:
    warnings.append(
        "`org.gradle.configuration-cache=true` detected in gradle.properties — `com.fyber.fairbid-sdk-plugin` "
        "resolves configurations at configuration time and can stall on Gradle 9 with configuration cache enabled. "
        "Use `--no-configuration-cache` (or set `org.gradle.configuration-cache=false` / use direct `com.fyber:fairbid-sdk` dependency)."
    )

# Check ADB device availability (non-blocking, quick; auto-detect standard SDK paths)
adb_devices = []
adb_path = shutil.which("adb")
if not adb_path:
    for cand in (
        os.environ.get("ANDROID_HOME"),
        os.environ.get("ANDROID_SDK_ROOT"),
        str(Path.home() / "Library/Android/sdk"),
        str(Path.home() / "Android/Sdk"),
    ):
        if cand and (Path(cand) / "platform-tools" / "adb").is_file():
            adb_path = str(Path(cand) / "platform-tools" / "adb")
            break
if adb_path:
    try:
        out = subprocess.check_output([adb_path, "devices"], stderr=subprocess.DEVNULL, timeout=3, text=True)
        for line in out.splitlines()[1:]:
            parts = line.split()
            if len(parts) >= 2 and parts[1] == "device":
                adb_devices.append(parts[0])
    except Exception:
        pass

report = {
    "project_root": str(root),
    "app_module": app_module_name,
    "build_dsl": dsl,
    "uses_version_catalog": uses_version_catalog,
    "files": {
        "root_gradle": str(root_gradle.relative_to(root)) if root_gradle else None,
        "settings_gradle": str(settings_gradle.relative_to(root)) if settings_gradle else None,
        "app_gradle": str(app_gradle.relative_to(root)) if app_gradle else None,
        "version_catalog": str(version_catalog.relative_to(root)) if uses_version_catalog else None,
        "manifest": str(manifest_file.relative_to(root)) if manifest_file.is_file() else None,
        "proguard": str(proguard_file.relative_to(root)) if proguard_file else None,
    },
    "versions": {
        "gradle": gradle_ver,
        "agp": agp_ver,
        "kotlin": kotlin_ver,
        "min_sdk": int(min_sdk) if min_sdk else None,
        "compile_sdk": int(compile_sdk) if compile_sdk else None,
        "target_sdk": int(target_sdk) if target_sdk else None,
    },
    "app_metadata": {
        "application_id": application_id,
        "namespace": namespace,
        "launcher_activity": launcher_activity,
        "application_class": application_class,
        "primary_language": primary_language,
        "kotlin_file_count": len(kt_files),
        "java_file_count": len(java_files),
        "ui_stack": ui_stack,
        "uses_recyclerview": uses_recyclerview,
    },
    "manifest_checks": {
        "has_internet_permission": has_internet_perm,
        "has_access_network_state_permission": has_network_state_perm,
        "has_tools_namespace": has_tools_ns,
        "has_admob_application_id": has_admob_app_id,
    },
    "mediation_scan": {
        "existing_sdks": existing_sdks,
        "competing_mediations": competing_mediations,
        "local_aars": local_aars,
        "conflicting_aars": conflicting_aars,
        "has_global_fyber_exclude": has_global_fyber_exclude,
    },
    "environment": {
        "has_gradlew": (root / "gradlew").is_file(),
        "gradle_jvmargs_xmx_mb": gradle_xmx_mb,
        "adb_available": bool(adb_path),
        "connected_devices": adb_devices,
    },
    "blockers": blockers,
    "warnings": warnings,
}

if fmt == "json":
    print(json.dumps(report, indent=2))
else:
    print("# FairBid Pre-Flight Scan Report")
    print()
    print(f"- **Project:** `{report['project_root']}` (module `:{app_module_name}`)")
    print(f"- **Build System:** `{dsl.upper()}` | Version Catalog: `{uses_version_catalog}` | Gradle: `{gradle_ver or 'unknown'}` | AGP: `{agp_ver or 'unknown'}` | Kotlin: `{kotlin_ver or 'none'}`")
    print(f"- **SDK Levels:** `minSdk={min_sdk or '?'}` | `compileSdk={compile_sdk or '?'}` | `targetSdk={target_sdk or '?'}`")
    print(f"- **App Identity:** `applicationId={application_id or 'UNKNOWN'}` | Launcher: `{launcher_activity or 'UNKNOWN'}` | Application: `{application_class or 'default'}`")
    print(f"- **Codebase:** `{primary_language}` ({len(kt_files)} kt / {len(java_files)} java) | UI: `{ui_stack}` | RecyclerView: `{uses_recyclerview}`")
    print(f"- **Existing Ad SDKs:** {', '.join(existing_sdks) if existing_sdks else 'None (clean slate — optimal for TTFI)'}")
    print(f"- **Live Verification:** `gradlew={'yes' if report['environment']['has_gradlew'] else 'no'}` | ADB devices: `{', '.join(adb_devices) if adb_devices else 'none connected'}`")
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
