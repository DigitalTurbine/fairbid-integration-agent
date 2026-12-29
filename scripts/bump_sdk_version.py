#!/usr/bin/env python3
"""
FairBid Integration Skills — Deterministic SDK Version Bumper

Updates the target FairBid Android and/or iOS SDK version across modular skills,
references, scripts, and README, then regenerates single-file agents and Cursor rules.

Usage:
  python3 scripts/bump_sdk_version.py --sdk 3.69.0 --dry-run
  python3 scripts/bump_sdk_version.py --android 3.69.0 --ios 3.69.0
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path
from typing import List, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+$")

ANDROID_FILES = [
    "skills/fairbid-android-integration/SKILL.md",
    "skills/fairbid-android-integration/references/setup-and-gradle.md",
    "skills/fairbid-android-integration/references/formats-standard.md",
    "skills/fairbid-android-integration/references/formats-native.md",
    "skills/fairbid-android-integration/references/networks-tpn.md",
    "skills/fairbid-android-integration/references/privacy-consent.md",
    "skills/fairbid-android-integration/references/troubleshooting-ttfi.md",
    "skills/fairbid-android-integration/scripts/resolve_networks.py",
    "skills/fairbid-android-integration/scripts/preflight.sh",
    "skills/fairbid-android-integration/scripts/verify_ttfi.sh",
]

IOS_FILES = [
    "skills/fairbid-ios-integration/SKILL.md",
    "skills/fairbid-ios-integration/references/setup-and-spm.md",
    "skills/fairbid-ios-integration/references/formats-standard.md",
    "skills/fairbid-ios-integration/references/formats-native.md",
    "skills/fairbid-ios-integration/references/networks-tpn.md",
    "skills/fairbid-ios-integration/references/privacy-consent.md",
    "skills/fairbid-ios-integration/references/troubleshooting-ttfi.md",
    "skills/fairbid-ios-integration/scripts/resolve_networks_ios.py",
    "skills/fairbid-ios-integration/scripts/preflight_ios.sh",
    "skills/fairbid-ios-integration/scripts/verify_ttfi_ios.sh",
]


def detect_current_version(skill_md: Path) -> str:
    txt = skill_md.read_text(encoding="utf-8")
    m = re.search(r"\*\*Target SDK:\*\*\s*`(\d+\.\d+\.\d+)`", txt)
    if not m:
        raise RuntimeError(f"Could not detect Target SDK version in {skill_md}")
    return m.group(1)


def replace_version(files: List[str], old_ver: str, new_ver: str, dry_run: bool) -> List[Tuple[str, int]]:
    changed: List[Tuple[str, int]] = []
    if old_ver == new_ver:
        return changed
    pat = re.compile(re.escape(old_ver))
    for rel in files:
        p = REPO_ROOT / rel
        if not p.is_file():
            continue
        txt = p.read_text(encoding="utf-8")
        new_txt, count = pat.subn(new_ver, txt)
        if count > 0:
            changed.append((rel, count))
            if not dry_run:
                p.write_text(new_txt, encoding="utf-8")
    return changed


def replace_scoped_block(
    rel: str,
    start_marker: str,
    end_marker: str,
    old_ver: str,
    new_ver: str,
    dry_run: bool,
) -> int:
    if old_ver == new_ver:
        return 0
    p = REPO_ROOT / rel
    if not p.is_file():
        return 0
    txt = p.read_text(encoding="utf-8")
    s_idx = txt.find(start_marker)
    if s_idx == -1:
        return 0
    e_idx = txt.find(end_marker, s_idx) if end_marker else len(txt)
    if e_idx == -1:
        e_idx = len(txt)
    block = txt[s_idx:e_idx]
    new_block, count = re.compile(re.escape(old_ver)).subn(new_ver, block)
    if count > 0 and not dry_run:
        p.write_text(txt[:s_idx] + new_block + txt[e_idx:], encoding="utf-8")
    return count


def replace_readme_versions(
    cur_android: str,
    new_android: str,
    cur_ios: str,
    new_ios: str,
    dry_run: bool,
) -> int:
    p = REPO_ROOT / "README.md"
    if not p.is_file():
        return 0
    txt = p.read_text(encoding="utf-8")
    new_txt = txt
    count = 0
    if new_android != cur_android:
        new_txt, n = re.subn(
            rf"(com\.fyber\.fairbid-sdk-plugin:){re.escape(cur_android)}",
            rf"\g<1>{new_android}",
            new_txt,
        )
        count += n
    if new_ios != cur_ios:
        new_txt, n = re.subn(
            rf"(FairBid-iOS-SPM:){re.escape(cur_ios)}",
            rf"\g<1>{new_ios}",
            new_txt,
        )
        count += n
    if new_android == new_ios and (new_android != cur_android or new_ios != cur_ios):
        new_txt, n = re.subn(
            r"(FairBid SDK \(`)[^`]+(`\))",
            rf"\g<1>{new_android}\g<2>",
            new_txt,
        )
        count += n
    elif new_android != new_ios and (new_android != cur_android or new_ios != cur_ios):
        new_txt, n = re.subn(
            r"(FairBid SDK \(`)[^`]+(`\))",
            rf"\g<1>Android {new_android} / iOS {new_ios}\g<2>",
            new_txt,
        )
        count += n
    if count > 0 and not dry_run:
        p.write_text(new_txt, encoding="utf-8")
    return count


def main() -> int:
    parser = argparse.ArgumentParser(description="Bump FairBid SDK target version across integration skills")
    parser.add_argument("--sdk", default=None, help="Set both Android and iOS SDK version (e.g. 3.69.0)")
    parser.add_argument("--android", default=None, help="Set Android SDK version (e.g. 3.69.0)")
    parser.add_argument("--ios", default=None, help="Set iOS SDK version (e.g. 3.69.0)")
    parser.add_argument("--dry-run", action="store_true", help="Preview replacements without modifying files")
    args = parser.parse_args()

    target_android = args.android or args.sdk
    target_ios = args.ios or args.sdk
    if not target_android and not target_ios:
        parser.error("Provide --sdk <X.Y.Z>, --android <X.Y.Z>, and/or --ios <X.Y.Z>.")

    for label, val in (("android", target_android), ("ios", target_ios)):
        if val and not SEMVER_RE.match(val):
            print(f"ERROR: Invalid {label} semver '{val}' (expected X.Y.Z)", file=sys.stderr)
            return 2

    cur_android = detect_current_version(REPO_ROOT / "skills/fairbid-android-integration/SKILL.md")
    cur_ios = detect_current_version(REPO_ROOT / "skills/fairbid-ios-integration/SKILL.md")
    final_android = target_android or cur_android
    final_ios = target_ios or cur_ios

    mode = "DRY RUN" if args.dry_run else "APPLY"
    print(f"[{mode}] Current versions: Android={cur_android}, iOS={cur_ios}")

    if target_android:
        hits = replace_version(ANDROID_FILES, cur_android, target_android, args.dry_run)
        bsf_n = replace_scoped_block(
            "scripts/build_single_file.py",
            "def render_android_cursor_rule",
            "def render_ios_cursor_rule",
            cur_android,
            target_android,
            args.dry_run,
        )
        if bsf_n:
            hits.append(("scripts/build_single_file.py (android)", bsf_n))
        print(f"[{mode}] Android {cur_android} -> {target_android}: {len(hits)} file(s)")
        for rel, cnt in hits:
            print(f"  - {rel} ({cnt} replacement(s))")

    if target_ios:
        hits = replace_version(IOS_FILES, cur_ios, target_ios, args.dry_run)
        bsf_n = replace_scoped_block(
            "scripts/build_single_file.py",
            "def render_ios_cursor_rule",
            "def write_or_check",
            cur_ios,
            target_ios,
            args.dry_run,
        )
        if bsf_n:
            hits.append(("scripts/build_single_file.py (ios)", bsf_n))
        print(f"[{mode}] iOS {cur_ios} -> {target_ios}: {len(hits)} file(s)")
        for rel, cnt in hits:
            print(f"  - {rel} ({cnt} replacement(s))")

    readme_n = replace_readme_versions(cur_android, final_android, cur_ios, final_ios, args.dry_run)
    if readme_n:
        print(f"[{mode}] README.md ({readme_n} replacement(s))")

    if not args.dry_run:
        res = subprocess.run(["python3", str(REPO_ROOT / "scripts/build_single_file.py")], cwd=REPO_ROOT)
        if res.returncode != 0:
            return res.returncode

    return 0


if __name__ == "__main__":
    sys.exit(main())
