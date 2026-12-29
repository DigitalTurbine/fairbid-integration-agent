#!/usr/bin/env python3
"""
FairBid Android Integration — Deterministic Public TPN Network Resolver

Fetches and parses Digital Turbine's public FairBid adapters_list.xml and emits
exact, syntax-valid Gradle dependencies (Kotlin DSL, Groovy DSL, or Version Catalog),
Maven repositories, and AndroidManifest updates (both <manifest> root and <application>)
for the requested mediation networks.

Zero external dependencies (Python 3 stdlib only).

Usage:
  python3 resolve_networks.py --networks "DT Exchange,AdMob,Pangle,Verve" --dsl kts
  python3 resolve_networks.py --networks "AdMob,AppLovin,Meta" --sdk 3.68.1 --dsl groovy
  python3 resolve_networks.py --list-networks
  python3 resolve_networks.py --file /path/to/adapters_list.xml --networks "Pangle,AdMob" --dsl json
"""

import argparse
import json
import re
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Dict, List, Optional, Tuple

LATEST_XML_URL = (
    "https://storage.googleapis.com/gcs-fairbid-sdk-assets-prod-useast1/"
    "fairbid-sdk/adapters_list.xml"
)

# Google's official AdMob Sample App ID — prevents instant IllegalStateException crash
# on startup when the publisher has not yet entered their production AdMob App ID.
ADMOB_PLACEHOLDER_RE = re.compile(r"ca-app-pub-x+~y+", re.IGNORECASE)
ADMOB_TEST_APP_ID = "ca-app-pub-3940256099942544~3347511713"

# Common publisher / console aliases -> canonical adapter name in adapters_list.xml
NETWORK_ALIASES: Dict[str, str] = {
    "dt exchange": "DT Exchange",
    "dtx": "DT Exchange",
    "fyber": "DT Exchange",
    "fyber marketplace": "DT Exchange",
    "marketplace": "DT Exchange",
    "admob": "AdMob/Google Bidding",
    "google": "AdMob/Google Bidding",
    "google admob": "AdMob/Google Bidding",
    "google bidding": "AdMob/Google Bidding",
    "admob/google bidding": "AdMob/Google Bidding",
    "gma": "AdMob/Google Bidding",
    "gam": "Google Ad Manager",
    "google ad manager": "Google Ad Manager",
    "applovin": "AppLovin",
    "applovin max": "AppLovin",
    "max": "AppLovin",
    "amazon": "Amazon Publisher Services",
    "aps": "Amazon Publisher Services",
    "amazon publisher services": "Amazon Publisher Services",
    "bigo": "BIGO Ads",
    "bigo ads": "BIGO Ads",
    "bigoads": "BIGO Ads",
    "chartboost": "Chartboost",
    "hyprmx": "HyprMX",
    "inmobi": "InMobi",
    "ironsource": "IronSource",
    "levelplay": "IronSource",
    "iron source": "IronSource",
    "liftoff": "Liftoff Monetize",
    "liftoff monetize": "Liftoff Monetize",
    "vungle": "Liftoff Monetize",
    "meta": "Meta Audience Network",
    "facebook": "Meta Audience Network",
    "fan": "Meta Audience Network",
    "audience network": "Meta Audience Network",
    "meta audience network": "Meta Audience Network",
    "mintegral": "Mintegral",
    "ogury": "Ogury",
    "pangle": "Pangle",
    "bytedance": "Pangle",
    "unity": "UnityAds",
    "unity ads": "UnityAds",
    "unityads": "UnityAds",
    "verve": "Verve Group",
    "verve group": "Verve Group",
    "hybid": "Verve Group",
}


def normalize_key(name: str) -> str:
    return re.sub(r"\s+", " ", name.strip().lower())


def fetch_xml(sdk_version: Optional[str], local_file: Optional[str], timeout: int) -> Tuple[ET.Element, str]:
    if local_file:
        p = Path(local_file)
        if not p.is_file():
            raise FileNotFoundError(f"adapters_list.xml not found at {local_file}")
        return ET.parse(p).getroot(), str(p)

    try:
        req = urllib.request.Request(LATEST_XML_URL, headers={"User-Agent": "fairbid-integration-agent/3.0"})
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return ET.fromstring(resp.read()), LATEST_XML_URL
    except (urllib.error.URLError, TimeoutError, ET.ParseError) as exc:
        raise RuntimeError(f"Could not fetch public adapters_list.xml from {LATEST_XML_URL}: {exc}")


def parse_maven_repos(raw: str) -> List[Dict[str, str]]:
    repos: List[Dict[str, str]] = []
    if not raw.strip():
        return repos
    # Extract name and url pairs inside maven { ... } blocks
    blocks = re.findall(r"maven\s*\{([^}]+)\}", raw, flags=re.DOTALL)
    for blk in blocks:
        url_m = re.search(r"url\s*(?:=\s*uri\()?\s*(['\"])(.*?)\1", blk)
        name_m = re.search(r"name\s*=?\s*(['\"])(.*?)\1", blk)
        if url_m:
            repos.append({
                "name": name_m.group(2) if name_m else "",
                "url": url_m.group(2),
            })
    return repos


def parse_maven_deps(raw: str) -> List[str]:
    deps: List[str] = []
    if not raw.strip():
        return deps
    for m in re.finditer(r"implementation\s*\(?\s*['\"]([^'\"]+)['\"]\s*\)?", raw):
        coord = m.group(1).strip()
        if coord and coord not in deps:
            deps.append(coord)
    return deps


def clean_xml_snippet(raw: str, safe_admob_id: bool) -> Tuple[str, bool]:
    if not raw.strip():
        return "", False
    lines = [line.strip() for line in raw.strip().splitlines() if line.strip()]
    snippet = "\n".join(lines)
    replaced_placeholder = False
    if safe_admob_id and ADMOB_PLACEHOLDER_RE.search(snippet):
        snippet = ADMOB_PLACEHOLDER_RE.sub(ADMOB_TEST_APP_ID, snippet)
        snippet = (
            "<!-- TODO: Replace Google test App ID below with your production AdMob App ID before release "
            "(test ID prevents startup crash during TTFI verification) -->\n" + snippet
        )
        replaced_placeholder = True
    return snippet, replaced_placeholder


def parse_catalog(root: ET.Element) -> Tuple[str, Dict[str, dict]]:
    android_sdk_ver = "3.68.1"
    for plat in root.findall("./fybersdk/platforms/platform"):
        if plat.attrib.get("id") == "android":
            android_sdk_ver = plat.attrib.get("version", android_sdk_ver)
            break

    adapters: Dict[str, dict] = {}
    for a in root.findall("./adapters/adapter"):
        name = a.attrib.get("name", "").strip()
        ap = a.find("android-platform")
        if not name or ap is None:
            continue
        adapters[name] = {
            "name": name,
            "version": ap.attrib.get("version", ""),
            "native_support": a.attrib.get("native-support", "").lower() == "yes",
            "guide_url": (a.findtext("integration-guide-link") or "").strip(),
            "maven_repositories": parse_maven_repos(ap.findtext("maven-repositories") or ""),
            "maven_dependencies": parse_maven_deps(ap.findtext("maven-dependencies") or ""),
            "manifest_root_raw": (ap.findtext("manifest-updates-root") or "").strip(),
            "manifest_app_raw": (ap.findtext("manifest-updates-application") or "").strip(),
        }
    return android_sdk_ver, adapters


def resolve_adapter(query: str, adapters: Dict[str, dict]) -> Tuple[Optional[dict], Optional[str]]:
    key = normalize_key(query)
    if key in {"gma nextgen", "nextgen", "google nextgen", "google mobile ads nextgen"}:
        return None, (
            "GMA NextGen uses the dedicated FairBid adapter artifact "
            "`com.fyber:fairbid-sdk-adapter-nextgen` (supports Native Ads; verify latest version in DT docs)."
        )
    if key in NETWORK_ALIASES:
        canonical = NETWORK_ALIASES[key]
        if canonical in adapters:
            return adapters[canonical], None
    # Exact case-insensitive match
    for name, info in adapters.items():
        if normalize_key(name) == key:
            return info, None
    # Substring fallback
    for name, info in adapters.items():
        if key in normalize_key(name) or normalize_key(name) in key:
            return info, None
    return None, None


def escape_double_quoted(val: str) -> str:
    return val.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$")


def to_toml_alias(coord: str) -> str:
    parts = coord.split(":")
    artifact = parts[1] if len(parts) >= 2 else coord
    clean = re.sub(r"[^a-zA-Z0-9]+", "-", artifact).strip("-").lower()
    return clean


def format_output(
    dsl: str,
    source: str,
    sdk_version: str,
    resolved: List[dict],
    unresolved: List[str],
    notes: List[str],
    safe_admob_id: bool,
) -> str:
    seen_repo_urls = set()
    all_repos: List[Dict[str, str]] = []
    seen_deps = set()
    all_deps: List[Tuple[str, str]] = []
    manifest_root_blocks: List[Tuple[str, str]] = []
    manifest_app_blocks: List[Tuple[str, str]] = []
    admob_test_used = False

    for item in resolved:
        for repo in item["maven_repositories"]:
            if repo["url"] not in seen_repo_urls:
                seen_repo_urls.add(repo["url"])
                all_repos.append(repo)
        for coord in item["maven_dependencies"]:
            if coord not in seen_deps:
                seen_deps.add(coord)
                all_deps.append((item["name"], coord))
        mr, _ = clean_xml_snippet(item["manifest_root_raw"], safe_admob_id=False)
        if mr:
            manifest_root_blocks.append((item["name"], mr))
        ma, replaced = clean_xml_snippet(item["manifest_app_raw"], safe_admob_id=safe_admob_id)
        if replaced:
            admob_test_used = True
        if ma:
            manifest_app_blocks.append((item["name"], ma))

    if dsl == "json":
        payload = {
            "source": source,
            "fairbid_android_sdk_version": sdk_version,
            "resolved": [
                {
                    "name": r["name"],
                    "version": r["version"],
                    "native_support": r["native_support"],
                    "maven_repositories": r["maven_repositories"],
                    "maven_dependencies": r["maven_dependencies"],
                    "manifest_updates_root": clean_xml_snippet(r["manifest_root_raw"], False)[0],
                    "manifest_updates_application": clean_xml_snippet(r["manifest_app_raw"], safe_admob_id)[0],
                }
                for r in resolved
            ],
            "unresolved": unresolved,
            "notes": notes,
            "admob_test_app_id_injected": admob_test_used,
        }
        return json.dumps(payload, indent=2)

    out: List[str] = []
    out.append(f"# FairBid TPN Resolution (SDK {sdk_version})")
    out.append(f"Source: `{source}` | Target DSL: `{dsl}`")
    out.append("")
    out.append("## Resolved Networks")
    for r in resolved:
        dep_note = "integrated by default in core SDK" if not r["maven_dependencies"] else ", ".join(r["maven_dependencies"])
        native_tag = " | Native: YES" if r["native_support"] else ""
        out.append(f"- **{r['name']}** (`v{r['version']}`{native_tag}): {dep_note}")
    for n in notes:
        out.append(f"- **Note:** {n}")
    if unresolved:
        out.append(f"- **Unresolved (check spelling / adapters_list.xml):** {', '.join(unresolved)}")

    if all_repos:
        out.append("")
        out.append("## Maven Repositories (`settings.gradle` / root `build.gradle`)")
        if dsl == "kts":
            out.append("```kotlin")
            for repo in all_repos:
                if repo["name"]:
                    safe_name = escape_double_quoted(repo["name"])
                    out.append(f'maven {{ name = "{safe_name}"; url = uri("{repo["url"]}") }}')
                else:
                    out.append(f'maven {{ url = uri("{repo["url"]}") }}')
            out.append("```")
        else:
            out.append("```groovy")
            for repo in all_repos:
                if repo["name"]:
                    safe_name = escape_double_quoted(repo["name"])
                    out.append(f'maven {{ name "{safe_name}"; url \'{repo["url"]}\' }}')
                else:
                    out.append(f"maven {{ url '{repo['url']}' }}")
            out.append("```")

    if all_deps:
        out.append("")
        if dsl == "toml":
            out.append("## Gradle Version Catalog (`gradle/libs.versions.toml` + `app/build.gradle.kts`)")
            out.append("```toml")
            out.append("[libraries]")
            for net_name, coord in all_deps:
                alias = to_toml_alias(coord)
                parts = coord.split(":")
                if len(parts) == 3:
                    out.append(f'{alias} = {{ group = "{parts[0]}", name = "{parts[1]}", version = "{parts[2]}" }} # {net_name}')
                else:
                    out.append(f'{alias} = "{coord}" # {net_name}')
            out.append("```")
            out.append("```kotlin")
            for net_name, coord in all_deps:
                alias = to_toml_alias(coord).replace("-", ".")
                out.append(f"implementation(libs.{alias}) // {net_name}")
            out.append("```")
        elif dsl == "kts":
            out.append("## Gradle Dependencies (`app/build.gradle.kts`)")
            out.append("```kotlin")
            for net_name, coord in all_deps:
                out.append(f'implementation("{coord}") // {net_name}')
            out.append("```")
        else:
            out.append("## Gradle Dependencies (`app/build.gradle`)")
            out.append("```groovy")
            for net_name, coord in all_deps:
                out.append(f"implementation '{coord}' // {net_name}")
            out.append("```")

    if manifest_root_blocks:
        out.append("")
        out.append("## AndroidManifest Root Updates (inside `<manifest>`, outside `<application>`)")
        out.append("```xml")
        for _, blk in manifest_root_blocks:
            out.append(blk)
        out.append("```")

    if manifest_app_blocks:
        out.append("")
        out.append("## AndroidManifest Application Updates (inside `<application>`)")
        out.append("```xml")
        for _, blk in manifest_app_blocks:
            out.append(blk)
        out.append("```")

    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description="Resolve FairBid-supported TPN dependencies from DT public adapters_list.xml")
    parser.add_argument("--networks", default="", help="Comma-separated network names (e.g. 'DT Exchange,AdMob,Pangle,Verve')")
    parser.add_argument("--sdk", default="latest", help="Target FairBid SDK version (e.g. 3.68.1 or latest)")
    parser.add_argument("--dsl", choices=["kts", "groovy", "toml", "json"], default="kts", help="Output format")
    parser.add_argument("--file", default=None, help="Optional local adapters_list.xml path (offline mode / testing)")
    parser.add_argument("--no-safe-admob-id", action="store_true", help="Keep raw placeholder ca-app-pub-xxx~yyy instead of crash-safe Google test ID")
    parser.add_argument("--list-networks", action="store_true", help="List all supported networks from the XML and exit")
    parser.add_argument("--timeout", type=int, default=15, help="HTTP fetch timeout in seconds")
    args = parser.parse_args()

    try:
        root, source = fetch_xml(args.sdk, args.file, args.timeout)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    sdk_version, adapters = parse_catalog(root)

    if args.list_networks:
        for name, info in adapters.items():
            nat = " (native)" if info["native_support"] else ""
            print(f"{name}: v{info['version']}{nat}")
        return 0

    raw_items = [x.strip() for x in re.split(r"[,\n;]+", args.networks) if x.strip()]
    if not raw_items:
        print("No networks specified. Pass --networks 'DT Exchange,AdMob,Pangle' or --list-networks.", file=sys.stderr)
        return 1

    resolved: List[dict] = []
    seen_canonical = set()
    unresolved: List[str] = []
    notes: List[str] = []

    for q in raw_items:
        info, note = resolve_adapter(q, adapters)
        if note:
            notes.append(note)
        elif info:
            if info["name"] not in seen_canonical:
                seen_canonical.add(info["name"])
                resolved.append(info)
        else:
            unresolved.append(q)

    print(format_output(
        dsl=args.dsl,
        source=source,
        sdk_version=sdk_version,
        resolved=resolved,
        unresolved=unresolved,
        notes=notes,
        safe_admob_id=not args.no_safe_admob_id,
    ))
    return 0 if not unresolved else 3


if __name__ == "__main__":
    sys.exit(main())
