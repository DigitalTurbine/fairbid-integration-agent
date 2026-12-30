#!/usr/bin/env python3
"""
FairBid iOS Integration — Deterministic Public TPN Network Resolver

Fetches and parses Digital Turbine's public FairBid adapters_list.xml (<ios-platform>)
and emits exact Swift Package Manager (SPM) dependencies, system frameworks/libraries,
and merged deduplicated Info.plist updates (SKAdNetworkItems, NSAppTransportSecurity,
and crash-safe GADApplicationIdentifier).

Zero external dependencies (Python 3 stdlib only).

Usage:
  python3 resolve_networks_ios.py --networks "DT Exchange,AdMob,Pangle,AppLovin" --format spm
  python3 resolve_networks_ios.py --networks "AdMob,Meta" --format plist
  python3 resolve_networks_ios.py --list-networks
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

FAIRBID_SPM_URL = "https://github.com/DigitalTurbine/FairBid-iOS-SPM"
ADMOB_PLACEHOLDER_RE = re.compile(r"ca-app-pub-x+~y+", re.IGNORECASE)
# Google's official iOS AdMob Sample App ID (prevents GADInvalidInitializationException at launch)
ADMOB_IOS_TEST_APP_ID = "ca-app-pub-3940256099942544~1458002511"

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
        req = urllib.request.Request(LATEST_XML_URL, headers={"User-Agent": "fairbid-integration-agent-ios/3.0"})
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return ET.fromstring(resp.read()), LATEST_XML_URL
    except (urllib.error.URLError, TimeoutError, ET.ParseError) as exc:
        raise RuntimeError(f"Could not fetch public adapters_list.xml from {LATEST_XML_URL}: {exc}")


LIB_NORMALIZE = {
    "++": "-lc++",
    "c++": "-lc++",
    "xml2": "-lxml2",
    "z": "-lz",
    "sqlite3": "-lsqlite3",
}


def parse_dash_list(raw: str) -> List[str]:
    items = []
    for line in raw.splitlines():
        s = line.strip()
        if not s:
            continue
        if s.startswith("- "):
            s = s[2:].strip()
        s = LIB_NORMALIZE.get(s, s)
        if s and s not in items:
            items.append(s)
    return items


def parse_plist_updates(raw: str) -> Dict[str, object]:
    skads = []
    for m in re.finditer(r"<string>\s*([a-zA-Z0-9._-]+\.skadnetwork)\s*</string>", raw):
        sid = m.group(1).strip().lower()
        if sid not in skads:
            skads.append(sid)
    gad_m = re.search(r"<key>GADApplicationIdentifier</key>\s*<string>([^<]+)</string>", raw)
    has_ats = "NSAppTransportSecurity" in raw
    return {
        "skadnetwork_ids": skads,
        "gad_application_identifier": gad_m.group(1).strip() if gad_m else None,
        "has_ats": has_ats,
    }


def parse_catalog(root: ET.Element) -> Tuple[str, Dict[str, dict]]:
    ios_sdk_ver = "3.68.1"
    for plat in root.findall("./fybersdk/platforms/platform"):
        if plat.attrib.get("id") == "ios":
            ios_sdk_ver = plat.attrib.get("version", ios_sdk_ver)
            break

    adapters: Dict[str, dict] = {}
    for a in root.findall("./adapters/adapter"):
        name = a.attrib.get("name", "").strip()
        ip = a.find("ios-platform")
        if not name or ip is None:
            continue
        spm_pkgs = []
        for pk in ip.findall("./spm-dependencies/package"):
            url = (pk.attrib.get("url") or "").strip()
            ver = (pk.attrib.get("version") or "").strip()
            rule = (pk.attrib.get("rule") or "exact").strip()
            products = [pr.attrib.get("name", "").strip() for pr in pk.findall("product") if pr.attrib.get("name")]
            if url:
                spm_pkgs.append({"url": url, "version": ver, "rule": rule, "products": products})

        plist_info = parse_plist_updates(ip.findtext("plist-updates") or "")
        adapters[name] = {
            "name": name,
            "version": ip.attrib.get("version", ""),
            "native_support": a.attrib.get("native-support", "").lower() == "yes",
            "spm_packages": spm_pkgs,
            "libraries": parse_dash_list(ip.findtext("libraries-list") or ""),
            "frameworks": parse_dash_list(ip.findtext("frameworks-list") or ""),
            "skadnetwork_ids": plist_info["skadnetwork_ids"],
            "gad_application_identifier": plist_info["gad_application_identifier"],
            "has_ats": plist_info["has_ats"],
        }
    return ios_sdk_ver, adapters


def resolve_adapter(query: str, adapters: Dict[str, dict]) -> Optional[dict]:
    key = normalize_key(query)
    if key in NETWORK_ALIASES:
        canonical = NETWORK_ALIASES[key]
        if canonical in adapters:
            return adapters[canonical]
    for name, info in adapters.items():
        if normalize_key(name) == key:
            return info
    for name, info in adapters.items():
        if key in normalize_key(name) or normalize_key(name) in key:
            return info
    return None


def package_identity(url: str) -> str:
    clean = url.rstrip("/")
    if clean.endswith(".git"):
        clean = clean[:-4]
    return clean.rsplit("/", 1)[-1]


def build_plist_xml(skads: List[str], gad_id: Optional[str], include_ats: bool, replaced_admob: bool) -> str:
    lines: List[str] = []
    if gad_id:
        if replaced_admob:
            lines.append("<!-- TODO: Replace Google iOS test App ID below with your production AdMob App ID before release -->")
        lines.append("<key>GADApplicationIdentifier</key>")
        lines.append(f"<string>{gad_id}</string>")
    if include_ats:
        lines.extend([
            "<key>NSAppTransportSecurity</key>",
            "<dict>",
            "    <key>NSAllowsArbitraryLoads</key>",
            "    <true/>",
            "    <key>NSAllowsArbitraryLoadsForMedia</key>",
            "    <true/>",
            "    <key>NSAllowsArbitraryLoadsInWebContent</key>",
            "    <true/>",
            "</dict>",
        ])
    if skads:
        lines.append("<key>SKAdNetworkItems</key>")
        lines.append("<array>")
        for sid in skads:
            lines.extend([
                "    <dict>",
                "        <key>SKAdNetworkIdentifier</key>",
                f"        <string>{sid}</string>",
                "    </dict>",
            ])
        lines.append("</array>")
    return "\n".join(lines)


def format_output(
    fmt: str,
    source: str,
    sdk_version: str,
    resolved: List[dict],
    unresolved: List[str],
    safe_admob_id: bool,
) -> str:
    seen_spm_urls = set()
    spm_packages: List[dict] = []
    all_skads: List[str] = []
    seen_skads = set()
    extra_libs: List[str] = []
    gad_id: Optional[str] = None
    replaced_admob = False
    needs_ats = True  # Always recommended for FairBid VAST trackers

    for item in resolved:
        for pk in item["spm_packages"]:
            if pk["url"] not in seen_spm_urls:
                seen_spm_urls.add(pk["url"])
                spm_packages.append({**pk, "network": item["name"]})
        for sid in item["skadnetwork_ids"]:
            if sid not in seen_skads:
                seen_skads.add(sid)
                all_skads.append(sid)
        for lib in item["libraries"]:
            if lib not in extra_libs:
                extra_libs.append(lib)
        if item["gad_application_identifier"] and not gad_id:
            raw_gad = item["gad_application_identifier"]
            if safe_admob_id and ADMOB_PLACEHOLDER_RE.search(raw_gad):
                gad_id = ADMOB_PLACEHOLDER_RE.sub(ADMOB_IOS_TEST_APP_ID, raw_gad)
                replaced_admob = True
            else:
                gad_id = raw_gad

    plist_xml = build_plist_xml(all_skads, gad_id, needs_ats, replaced_admob)

    if fmt == "json":
        payload = {
            "source": source,
            "fairbid_ios_sdk_version": sdk_version,
            "fairbid_spm": {"url": FAIRBID_SPM_URL, "version": sdk_version, "product": "FairBidSDK"},
            "resolved": resolved,
            "unresolved": unresolved,
            "deduplicated_skadnetwork_count": len(all_skads),
            "deduplicated_skadnetwork_ids": all_skads,
            "gad_application_identifier": gad_id,
            "admob_test_app_id_injected": replaced_admob,
            "linker_flags": ["-ObjC"],
            "extra_libraries": extra_libs,
            "info_plist_snippet": plist_xml,
        }
        return json.dumps(payload, indent=2)

    if fmt == "plist":
        return plist_xml

    out: List[str] = []
    out.append(f"# FairBid iOS TPN Resolution (SDK {sdk_version})")
    out.append(f"Source: `{source}` | Mandatory Linker Flag: `-ObjC` | Min iOS: `15.0`")
    out.append("")
    out.append("## Resolved Networks")
    for r in resolved:
        dep_note = (
            "bundled in FairBidSDK SPM (`FMPAdapter`)"
            if not r["spm_packages"]
            else ", ".join(f"{pk['products'][0] if pk['products'] else package_identity(pk['url'])} ({pk['version']})" for pk in r["spm_packages"])
        )
        native_tag = " | Native: YES" if r["native_support"] else ""
        out.append(f"- **{r['name']}** (`v{r['version']}`{native_tag}): {dep_note}")
    if unresolved:
        out.append(f"- **Unresolved (check spelling / adapters_list.xml):** {', '.join(unresolved)}")

    out.append("")
    out.append("## Swift Package Manager Dependencies (`Package.swift` / Xcode SPM)")
    out.append("```swift")
    out.append(f'.package(url: "{FAIRBID_SPM_URL}", exact: "{sdk_version}"), // FairBidSDK (includes DT Exchange)')
    for pk in spm_packages:
        out.append(f'.package(url: "{pk["url"]}", exact: "{pk["version"]}"), // {pk["network"]}')
    out.append("```")
    out.append("```swift")
    out.append('// Target product dependencies:')
    out.append('.product(name: "FairBidSDK", package: "FairBid-iOS-SPM"),')
    for pk in spm_packages:
        ident = package_identity(pk["url"])
        for prod in pk["products"]:
            out.append(f'.product(name: "{prod}", package: "{ident}"), // {pk["network"]}')
    out.append("```")

    if extra_libs:
        out.append("")
        out.append("## Additional Linker Flags / Libraries")
        out.append(f"- Always keep **`-ObjC`** in `OTHER_LDFLAGS`.")
        out.append(f"- Adapter-declared flags/libraries: `{', '.join(extra_libs)}`")

    out.append("")
    out.append(f"## Merged `Info.plist` Updates ({len(all_skads)} deduplicated SKAdNetwork IDs)")
    out.append("```xml")
    out.append(plist_xml)
    out.append("```")
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description="Resolve FairBid iOS TPN SPM packages & Info.plist from DT public adapters_list.xml")
    parser.add_argument("--networks", default="", help="Comma-separated network names (e.g. 'DT Exchange,AdMob,Pangle')")
    parser.add_argument("--sdk", default="latest", help="Target FairBid iOS SDK version (e.g. 3.68.1 or latest)")
    parser.add_argument("--format", choices=["spm", "plist", "json"], default="spm", help="Output format")
    parser.add_argument("--file", default=None, help="Optional local adapters_list.xml path (offline mode / testing)")
    parser.add_argument("--no-safe-admob-id", action="store_true", help="Keep raw placeholder ca-app-pub-xxx~yyy instead of crash-safe Google iOS test ID")
    parser.add_argument("--list-networks", action="store_true", help="List all supported iOS networks and exit")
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
    seen = set()
    unresolved: List[str] = []
    for q in raw_items:
        info = resolve_adapter(q, adapters)
        if info:
            if info["name"] not in seen:
                seen.add(info["name"])
                resolved.append(info)
        else:
            unresolved.append(q)

    print(format_output(
        fmt=args.format,
        source=source,
        sdk_version=sdk_version,
        resolved=resolved,
        unresolved=unresolved,
        safe_admob_id=not args.no_safe_admob_id,
    ))
    return 0 if not unresolved else 3


if __name__ == "__main__":
    sys.exit(main())
