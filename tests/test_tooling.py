#!/usr/bin/env python3
"""Automated verification suite for fairbid-integration-agent v3.0 TTFI tooling."""

import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SKILL_SCRIPTS = REPO_ROOT / "skills" / "fairbid-android-integration" / "scripts"
PREFLIGHT = SKILL_SCRIPTS / "preflight.sh"
RESOLVE_NETWORKS = SKILL_SCRIPTS / "resolve_networks.py"
VERIFY_TTFI = SKILL_SCRIPTS / "verify_ttfi.sh"
IOS_SCRIPTS = REPO_ROOT / "skills" / "fairbid-ios-integration" / "scripts"
PREFLIGHT_IOS = IOS_SCRIPTS / "preflight_ios.sh"
RESOLVE_NETWORKS_IOS = IOS_SCRIPTS / "resolve_networks_ios.py"
VERIFY_TTFI_IOS = IOS_SCRIPTS / "verify_ttfi_ios.sh"
INSTALL_SH = REPO_ROOT / "scripts" / "install.sh"
BUILD_SINGLE = REPO_ROOT / "scripts" / "build_single_file.py"

SAMPLE_IOS_ADAPTERS_XML = """<?xml version="1.0" encoding="UTF-8"?>
<dev-portal-configs>
  <fybersdk name="Fyber">
    <platforms>
      <platform name="iOS Platform" id="ios" version="3.68.1"/>
    </platforms>
  </fybersdk>
  <adapters>
    <adapter name="DT Exchange" native-support="yes">
      <ios-platform id="ios" version="8.4.10">
        <plist-updates/>
      </ios-platform>
    </adapter>
    <adapter name="AdMob/Google Bidding" native-support="yes">
      <ios-platform id="ios" version="13.13.0">
        <spm-dependencies>
          <package url="https://github.com/googleads/swift-package-manager-google-mobile-ads" version="13.13.0" rule="exact">
            <product name="GoogleMobileAds" />
          </package>
        </spm-dependencies>
        <libraries-list>-ObjC</libraries-list>
        <plist-updates><![CDATA[
          <key>GADApplicationIdentifier</key>
          <string>ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy</string>
          <key>SKAdNetworkItems</key>
          <array>
            <dict><key>SKAdNetworkIdentifier</key><string>cstr6suwn9.skadnetwork</string></dict>
            <dict><key>SKAdNetworkIdentifier</key><string>4fzdc2evr5.skadnetwork</string></dict>
          </array>
        ]]></plist-updates>
      </ios-platform>
    </adapter>
    <adapter name="Pangle" native-support="yes">
      <ios-platform id="ios" version="8.4.0.9">
        <spm-dependencies>
          <package url="https://github.com/bytedance/AdsGlobalPackage" version="8.4.0-release.9" rule="exact">
            <product name="AdsGlobalPackage" />
          </package>
        </spm-dependencies>
        <libraries-list>-libresolv.9.tbd</libraries-list>
        <plist-updates><![CDATA[
          <key>SKAdNetworkItems</key>
          <array>
            <dict><key>SKAdNetworkIdentifier</key><string>cstr6suwn9.skadnetwork</string></dict>
            <dict><key>SKAdNetworkIdentifier</key><string>22mmun2rn5.skadnetwork</string></dict>
          </array>
        ]]></plist-updates>
      </ios-platform>
    </adapter>
  </adapters>
</dev-portal-configs>
"""

SAMPLE_ADAPTERS_XML = """<?xml version="1.0" encoding="UTF-8"?>
<dev-portal-configs>
  <fybersdk name="Fyber">
    <platforms>
      <platform name="Android Platform" id="android" version="3.68.1"/>
    </platforms>
  </fybersdk>
  <adapters>
    <adapter name="DT Exchange" native-support="yes">
      <android-platform id="android" version="8.5.1">
        <maven-repositories/>
        <maven-dependencies/>
        <manifest-updates-root/>
        <manifest-updates-application/>
      </android-platform>
    </adapter>
    <adapter name="AdMob/Google Bidding" native-support="yes">
      <android-platform id="android" version="25.0.0">
        <maven-repositories/>
        <maven-dependencies><![CDATA[
          implementation 'com.google.android.gms:play-services-ads:25.0.0'
        ]]></maven-dependencies>
        <manifest-updates-root/>
        <manifest-updates-application><![CDATA[
          <meta-data
            android:name="com.google.android.gms.ads.APPLICATION_ID"
            android:value="ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy" />
        ]]></manifest-updates-application>
      </android-platform>
    </adapter>
    <adapter name="Pangle" native-support="yes">
      <android-platform id="android" version="8.4.0.5">
        <maven-repositories><![CDATA[
          maven {
            name "Pangle's maven repository"
            url 'https://artifact.bytedance.com/repository/pangle'
          }
        ]]></maven-repositories>
        <maven-dependencies><![CDATA[
          implementation 'com.pangle.global:pag-sdk:8.4.0.5'
        ]]></maven-dependencies>
        <manifest-updates-root><![CDATA[
          <uses-permission android:name="android.permission.WAKE_LOCK" />
        ]]></manifest-updates-root>
        <manifest-updates-application/>
      </android-platform>
    </adapter>
    <adapter name="Verve Group" native-support="">
      <android-platform id="android" version="3.10.0">
        <maven-repositories><![CDATA[
          maven {
            name "Verve Group's maven repository"
            url 'https://verve.jfrog.io/artifactory/verve-gradle-release'
          }
        ]]></maven-repositories>
        <maven-dependencies><![CDATA[
          implementation 'net.pubnative:hybid.sdk:3.10.0'
        ]]></maven-dependencies>
        <manifest-updates-root><![CDATA[
          <uses-permission android:name="android.permission.INTERNET" />
        ]]></manifest-updates-root>
        <manifest-updates-application/>
      </android-platform>
    </adapter>
  </adapters>
</dev-portal-configs>
"""


def write_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


class TestSingleSourceBuilder(unittest.TestCase):
    def test_generated_files_are_in_sync(self):
        res = subprocess.run(
            ["python3", str(BUILD_SINGLE), "--check"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, msg=res.stderr + res.stdout)


class TestPreflightScanner(unittest.TestCase):
    def test_clean_compose_kts_project(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "settings.gradle.kts", 'rootProject.name = "Demo"\ninclude(":app")\n')
            write_file(root / "gradle/libs.versions.toml", '[versions]\nagp = "8.5.0"\nkotlin = "2.1.0"\n[libraries]\nandroidx-compose-ui = "androidx.compose.ui:ui:1.7.0"\n')
            write_file(
                root / "app/build.gradle.kts",
                """
plugins { id("com.android.application") }
android {
    namespace = "com.example.composeapp"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.example.composeapp"
        minSdk = 24
        targetSdk = 35
    }
    buildFeatures { compose = true }
}
""",
            )
            write_file(
                root / "app/src/main/AndroidManifest.xml",
                """<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <application android:name=".MyApp">
        <activity android:name=".MainActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
""",
            )
            write_file(root / "app/src/main/java/com/example/composeapp/MainActivity.kt", "class MainActivity\n")

            res = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            data = json.loads(res.stdout)
            self.assertEqual(data["build_dsl"], "kts")
            self.assertTrue(data["uses_version_catalog"])
            self.assertEqual(data["versions"]["kotlin"], "2.1.0")
            self.assertEqual(data["app_metadata"]["application_id"], "com.example.composeapp")
            self.assertEqual(data["app_metadata"]["launcher_activity"], ".MainActivity")
            self.assertEqual(data["app_metadata"]["ui_stack"], "jetpack-compose")
            self.assertEqual(data["blockers"], [])

    def test_detects_competing_mediation_and_aar_blockers(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root / "build.gradle.kts",
                'plugins { id("org.jetbrains.kotlin.android") version "1.9.20" apply false }\n',
            )
            write_file(
                root / "app/build.gradle.kts",
                """
plugins { id("com.android.application") }
android {
    defaultConfig {
        applicationId = "com.example.legacy"
        minSdk = 21
    }
}
configurations.all { exclude(group = "com.fyber", module = "marketplace-sdk") }
dependencies {
    implementation("com.applovin:applovin-sdk:12.6.0")
    implementation("com.applovin.mediation:fyber-adapter:8.3.0.0")
}
""",
            )
            write_file(root / "app/libs/fyber-marketplace-8.4.1.aar", "fake-aar")
            write_file(root / "app/libs/omsdk-android-1.5.4-release.aar", "fake-aar")
            write_file(root / "app/src/main/java/Main.kt", "class Main\n")

            res = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            data = json.loads(res.stdout)
            joined = "\n".join(data["blockers"])
            self.assertIn("Kotlin 1.9.20 < 2.1.0", joined)
            self.assertIn("CRITICAL DUPLICATE AAR CONFLICT", joined)
            self.assertIn("EXISTING MEDIATION DETECTED", joined)
            self.assertIn("Global Gradle exclude", joined)

    def test_warns_on_commented_or_low_gradle_heap(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "gradle.properties", "# org.gradle.jvmargs=-Xmx2048m\nandroid.useAndroidX=true\n")
            write_file(root / "app/build.gradle", "plugins { id 'com.android.application' }\n")
            res1 = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res1.returncode, 0, msg=res1.stderr)
            d1 = json.loads(res1.stdout)
            self.assertIsNone(d1["environment"]["gradle_jvmargs_xmx_mb"])
            self.assertTrue(any("Gradle JVM heap" in w for w in d1["warnings"]))

            write_file(root / "gradle.properties", "org.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8\n")
            res2 = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res2.returncode, 0, msg=res2.stderr)
            d2 = json.loads(res2.stdout)
            self.assertEqual(d2["environment"]["gradle_jvmargs_xmx_mb"], 4096)
            self.assertFalse(any("Gradle JVM heap" in w for w in d2["warnings"]))

    def test_parses_parenthesized_sdk_versions_camel_kotlin_and_ignores_ads_identifier(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "build.gradle", "buildscript { ext.kotlinVersion = '1.6.10' }\n")
            write_file(
                root / "app/build.gradle",
                """
plugins { id 'com.android.application' }
android {
    compileSdkVersion(35)
    defaultConfig {
        minSdkVersion(24)
        targetSdkVersion(35)
    }
}
dependencies {
    implementation 'com.google.android.gms:play-services-ads-identifier:17.1.0'
}
""",
            )
            write_file(root / "app/src/main/java/Main.kt", "class Main\n")
            res = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            d = json.loads(res.stdout)
            self.assertEqual(d["versions"]["kotlin"], "1.6.10")
            self.assertEqual(d["versions"]["min_sdk"], 24)
            self.assertEqual(d["versions"]["compile_sdk"], 35)
            self.assertEqual(d["versions"]["target_sdk"], 35)
            self.assertNotIn("Google AdMob / GMA", d["mediation_scan"]["existing_sdks"])

    def test_parses_agp9_release_compile_sdk_compose_kotlin_and_config_cache_warn(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root / "build.gradle.kts",
                'plugins { id("com.android.application") version "9.5.3" apply false\n id("org.jetbrains.kotlin.plugin.compose") version "2.5.0" apply false }\n',
            )
            write_file(
                root / "gradle.properties",
                "org.gradle.jvmargs=-Xmx4096m\norg.gradle.configuration-cache=true\n",
            )
            write_file(
                root / "app/build.gradle.kts",
                """
plugins { id("com.android.application"); id("org.jetbrains.kotlin.plugin.compose") }
android {
    namespace = "com.minesweeper"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { applicationId = "io.github.example.minesweeper"; minSdk = 31; targetSdk = 36 }
}
""",
            )
            write_file(root / "app/src/main/kotlin/com/minesweeper/MainActivity.kt", "class MainActivity\n")
            res = subprocess.run(["bash", str(PREFLIGHT), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            d = json.loads(res.stdout)
            self.assertEqual(d["versions"]["compile_sdk"], 37)
            self.assertEqual(d["versions"]["kotlin"], "2.5.0")
            self.assertTrue(any("configuration-cache" in w for w in d["warnings"]))


class TestResolveNetworks(unittest.TestCase):
    def test_kts_resolution_with_manifest_root_and_safe_admob(self):
        with tempfile.TemporaryDirectory() as tmp:
            xml_path = Path(tmp) / "adapters_list.xml"
            write_file(xml_path, SAMPLE_ADAPTERS_XML)

            res = subprocess.run(
                [
                    "python3",
                    str(RESOLVE_NETWORKS),
                    "--file",
                    str(xml_path),
                    "--networks",
                    "DT Exchange, AdMob, Pangle, Verve, GMA NextGen",
                    "--dsl",
                    "kts",
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            out = res.stdout
            self.assertIn('implementation("com.google.android.gms:play-services-ads:25.0.0")', out)
            self.assertIn('implementation("com.pangle.global:pag-sdk:8.4.0.5")', out)
            self.assertIn('url = uri("https://artifact.bytedance.com/repository/pangle")', out)
            self.assertIn("android.permission.WAKE_LOCK", out)
            self.assertIn("ca-app-pub-3940256099942544~3347511713", out)
            self.assertNotIn("ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy", out)
            self.assertIn("fairbid-sdk-adapter-nextgen", out)

    def test_toml_and_json_outputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            xml_path = Path(tmp) / "adapters_list.xml"
            write_file(xml_path, SAMPLE_ADAPTERS_XML)

            res_json = subprocess.run(
                ["python3", str(RESOLVE_NETWORKS), "--file", str(xml_path), "--networks", "Pangle,AdMob", "--dsl", "json"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res_json.returncode, 0)
            payload = json.loads(res_json.stdout)
            self.assertEqual(payload["fairbid_android_sdk_version"], "3.68.1")
            self.assertTrue(payload["admob_test_app_id_injected"])

            res_toml = subprocess.run(
                ["python3", str(RESOLVE_NETWORKS), "--file", str(xml_path), "--networks", "Pangle", "--dsl", "toml"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res_toml.returncode, 0)
            self.assertIn("[libraries]", res_toml.stdout)
            self.assertIn('pag-sdk = { group = "com.pangle.global", name = "pag-sdk", version = "8.4.0.5" }', res_toml.stdout)

    def test_groovy_escapes_apostrophe_in_repo_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            xml_path = Path(tmp) / "adapters_list.xml"
            write_file(xml_path, SAMPLE_ADAPTERS_XML)
            res = subprocess.run(
                ["python3", str(RESOLVE_NETWORKS), "--file", str(xml_path), "--networks", "Pangle,Verve", "--dsl", "groovy"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            self.assertIn('maven { name "Pangle\'s maven repository"; url \'https://artifact.bytedance.com/repository/pangle\' }', res.stdout)
            self.assertIn('maven { name "Verve Group\'s maven repository"; url \'https://verve.jfrog.io/artifactory/verve-gradle-release\' }', res.stdout)
            self.assertNotIn("name 'Pangle's", res.stdout)


class TestVerifyTTFI(unittest.TestCase):
    def test_passes_clean_fairbid_integration(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "settings.gradle.kts", 'pluginManagement { plugins { id("com.fyber.fairbid-sdk-plugin") version "3.68.1" } }\n')
            write_file(root / "build.gradle.kts", 'plugins { id("org.jetbrains.kotlin.android") version "2.1.0" apply false }\n')
            write_file(
                root / "app/build.gradle.kts",
                'plugins { id("com.fyber.fairbid-sdk-plugin"); id("com.android.application") }\nandroid { defaultConfig { applicationId = "com.example.ok"; minSdk = 23 } }\n',
            )
            write_file(
                root / "app/src/main/AndroidManifest.xml",
                """<manifest xmlns:android="http://schemas.android.com/apk/res/android">
                  <uses-permission android:name="android.permission.INTERNET" />
                  <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
                  <application>
                    <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-3940256099942544~3347511713" />
                  </application>
                </manifest>""",
            )
            write_file(
                root / "app/src/main/res/layout/native_ad_item.xml",
                '<com.fyber.fairbid.ads.nativead.NativeAdView xmlns:android="http://schemas.android.com/apk/res/android"/>',
            )
            write_file(
                root / "app/src/main/java/com/example/ok/MainActivity.kt",
                """
package com.example.ok
import android.app.Activity
import android.util.Log
import com.fyber.FairBid
import com.fyber.fairbid.ads.Native
import com.fyber.fairbid.ads.nativead.NativeAdView
class MainActivity : Activity() {
    fun init() {
        Log.d("FairBidTTFI", "SDK_START")
        FairBid.configureForAppId("123456").enableLogs().start(this)
        val adView: NativeAdView? = null
        adView?.adChoicesView = null
        nativeAd.adListener = null
        adView?.setNativeAd(nativeAd)
    }
}
""",
            )
            res = subprocess.run(["bash", str(VERIFY_TTFI), str(root)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            self.assertIn("Gate 1 PASSED", res.stdout)

    def test_catches_hallucinated_apis_and_admob_crash_placeholder(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "build.gradle.kts", 'plugins { id("org.jetbrains.kotlin.android") version "1.9.20" apply false }\n')
            write_file(
                root / "app/build.gradle.kts",
                'plugins { id("com.android.application") }\ndependencies { implementation("com.fyber:fairbid-sdk:3.68.1") }\n',
            )
            write_file(
                root / "app/src/main/AndroidManifest.xml",
                """<manifest xmlns:android="http://schemas.android.com/apk/res/android">
                  <application>
                    <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy" />
                  </application>
                </manifest>""",
            )
            write_file(
                root / "app/src/main/java/Bad.kt",
                "import com.fyber.fairbid.sdk.FairBid\nfun x() { Native.show(\"123\") }\n",
            )
            res = subprocess.run(["bash", str(VERIFY_TTFI), str(root)], capture_output=True, text=True)
            self.assertNotEqual(res.returncode, 0)
            combined = res.stdout + res.stderr
            self.assertIn("Kotlin 1.9.20 < 2.1.0", combined)
            self.assertIn("Wrong package `com.fyber.fairbid.sdk.FairBid`", combined)
            self.assertIn("Non-existent `Native.show(...)`", combined)
            self.assertIn("Unreplaced AdMob placeholder", combined)


class TestInstaller(unittest.TestCase):
    def test_install_all_creates_multi_harness_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            res = subprocess.run(
                ["bash", str(INSTALL_SH), "--all", f"--dir={tmp}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            root = Path(tmp)
            expected = [
                root / "FAIRBID_ANDROID_AGENT.md",
                root / ".fairbid/scripts/preflight.sh",
                root / ".fairbid/scripts/resolve_networks.py",
                root / ".fairbid/scripts/verify_ttfi.sh",
                root / ".agents/skills/fairbid-android-integration/SKILL.md",
                root / ".agents/skills/fairbid-android-integration/references/formats-native.md",
                root / ".claude/skills/fairbid-android-integration/SKILL.md",
                root / ".cursor/rules/fairbid-android-integration.mdc",
            ]
            for p in expected:
                self.assertTrue(p.is_file(), f"Missing installed file: {p}")
            for script in (
                root / ".fairbid/scripts/preflight.sh",
                root / ".fairbid/scripts/resolve_networks.py",
                root / ".fairbid/scripts/verify_ttfi.sh",
            ):
                mode = script.stat().st_mode
                self.assertTrue(mode & stat.S_IXUSR, f"Script not executable: {script}")

    def test_install_local_auto_detects_existing_cursor_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / ".cursor").mkdir()
            res = subprocess.run(
                ["bash", str(INSTALL_SH), "--local", f"--dir={tmp}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            self.assertTrue((root / "FAIRBID_ANDROID_AGENT.md").is_file())
            self.assertTrue((root / ".cursor/rules/fairbid-android-integration.mdc").is_file())
            self.assertFalse((root / ".claude").exists())

    def test_install_ios_and_both_platforms(self):
        with tempfile.TemporaryDirectory() as tmp:
            res = subprocess.run(
                ["bash", str(INSTALL_SH), "--all", "--both", f"--dir={tmp}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            root = Path(tmp)
            for p in (
                root / "FAIRBID_ANDROID_AGENT.md",
                root / "FAIRBID_IOS_AGENT.md",
                root / ".fairbid/scripts/preflight_ios.sh",
                root / ".fairbid/scripts/resolve_networks_ios.py",
                root / ".fairbid/scripts/verify_ttfi_ios.sh",
                root / ".agents/skills/fairbid-ios-integration/SKILL.md",
                root / ".claude/skills/fairbid-ios-integration/SKILL.md",
                root / ".cursor/rules/fairbid-ios-integration.mdc",
            ):
                self.assertTrue(p.is_file(), f"Missing installed iOS/Android file: {p}")

    def test_auto_detects_ios_xcodeproj_only_and_dual_nested_projects(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "X2048.xcodeproj/project.pbxproj", "// pbxproj\n")
            res = subprocess.run(
                ["bash", str(INSTALL_SH), "--all", f"--dir={tmp}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            self.assertTrue((root / "FAIRBID_IOS_AGENT.md").is_file(), "Should auto-detect iOS from .xcodeproj alone")
            self.assertFalse((root / "FAIRBID_ANDROID_AGENT.md").exists(), "Should not fall back to Android on pure iOS repo")
            self.assertIn("bash ", res.stdout)
            self.assertIn("/.fairbid/scripts/verify_ttfi_ios.sh . --build", res.stdout)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root / "android/settings.gradle.kts", 'include(":app")\n')
            write_file(root / "ios/Demo.xcodeproj/project.pbxproj", "// pbxproj\n")
            res = subprocess.run(
                ["bash", str(INSTALL_SH), "--local", f"--dir={tmp}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            self.assertTrue((root / "FAIRBID_ANDROID_AGENT.md").is_file())
            self.assertTrue((root / "FAIRBID_IOS_AGENT.md").is_file())


class TestIOSPreflightAndResolver(unittest.TestCase):
    def test_ios_preflight_detects_missing_objc_low_ios_and_legacy_pods(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root / "Demo.xcodeproj/project.pbxproj",
                """
                IPHONEOS_DEPLOYMENT_TARGET = 13.0;
                PRODUCT_BUNDLE_IDENTIFIER = "com.example.demoios";
                """,
            )
            write_file(root / "Podfile", "pod 'FairBidSDK', '3.68.0'\npod 'AppLovinSDK'\n")
            write_file(
                root / "Demo/Info.plist",
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>GADApplicationIdentifier</key>
  <string>ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy</string>
</dict></plist>""",
            )
            write_file(root / "Demo/App.swift", "import SwiftUI\nstruct MyApp: App {}\n")
            res = subprocess.run(["bash", str(PREFLIGHT_IOS), str(root), "--json"], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            data = json.loads(res.stdout)
            joined = "\n".join(data["blockers"])
            self.assertIn("IPHONEOS_DEPLOYMENT_TARGET=13.0 < 15.0", joined)
            self.assertIn("Missing mandatory `-ObjC`", joined)
            self.assertIn("Legacy CocoaPods", joined)
            self.assertIn("EXISTING MEDIATION DETECTED", joined)
            self.assertIn("Placeholder GADApplicationIdentifier", joined)
            self.assertEqual(data["codebase"]["ui_stack"], "swiftui")

    def test_ios_resolver_deduplicates_skadnetworks_and_injects_safe_admob(self):
        with tempfile.TemporaryDirectory() as tmp:
            xml_path = Path(tmp) / "adapters_list.xml"
            write_file(xml_path, SAMPLE_IOS_ADAPTERS_XML)
            res = subprocess.run(
                ["python3", str(RESOLVE_NETWORKS_IOS), "--file", str(xml_path), "--networks", "DT Exchange, AdMob, Pangle", "--format", "json"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            payload = json.loads(res.stdout)
            self.assertEqual(payload["fairbid_ios_sdk_version"], "3.68.1")
            self.assertEqual(payload["deduplicated_skadnetwork_count"], 3)
            self.assertTrue(payload["admob_test_app_id_injected"])
            self.assertEqual(payload["gad_application_identifier"], "ca-app-pub-3940256099942544~1458002511")


class TestIOSVerifyTTFI(unittest.TestCase):
    def test_ios_verify_passes_clean_project(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root / "Clean.xcodeproj/project.pbxproj",
                """
                repositoryURL = "https://github.com/DigitalTurbine/FairBid-iOS-SPM";
                IPHONEOS_DEPLOYMENT_TARGET = 15.0;
                PRODUCT_BUNDLE_IDENTIFIER = "com.example.cleanios";
                OTHER_LDFLAGS = (
                    "$(inherited)",
                    "-ObjC",
                );
                """,
            )
            # Simulate SPM headers inside .fairbid-derived-data (created by Gate 2 xcodebuild)
            write_file(
                root / ".fairbid-derived-data/SourcePackages/checkouts/FairBid-iOS-SPM/FairBidSDK.h",
                "typedef NS_ENUM(NSInteger, FYBLogLevel) { FYBLogLevelVerbose };\n@interface FYBNativeAdView : UIView @end\n",
            )
            write_file(
                root / "Clean/Info.plist",
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>NSUserTrackingUsageDescription</key><string>Ads</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>""",
            )
            write_file(
                root / "Clean/AppDelegate.swift",
                """
import FairBidSDK
import os
class AppDelegate: NSObject, FairBidDelegate, FYBBannerDelegate {
    let ttfi = OSLog(subsystem: "com.fyber.fairbid", category: "FairBidTTFI")
    func boot() {
        let opts = FYBStartOptions()
        opts.logLevel = .verbose
        FairBid.delegate = self
        FairBid.start(withAppId: "123456", options: opts)
    }
    func mediationStarted() {}
    func mediationFailedToStartWithError(_ error: Error) {}
    func networkStarted(_ network: FYBMediatedNetwork) {}
    func network(_ network: FYBMediatedNetwork, failedToStartWithError error: Error) {}
    func bannerDidFail(toLoad placementId: String, withError error: Error) {}
}
""",
            )
            res = subprocess.run(["bash", str(VERIFY_TTFI_IOS), str(root)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
            self.assertIn("Gate 1 PASSED", res.stdout)

    def test_ios_verify_catches_silent_swift_bridging_traps_and_outdated_native_apis(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root / "Bad.xcodeproj/project.pbxproj",
                'repositoryURL = "https://github.com/DigitalTurbine/FairBid-iOS-SPM";\nIPHONEOS_DEPLOYMENT_TARGET = 14.0;\n',
            )
            write_file(
                root / "Bad/Ads.swift",
                """
import FairBidSDK
class Bad: FYBMediationDelegate {
    func x() {
        FairBid.setLogLevel(FYBLogLevel.verbose)
        FYBBanner.showBanner(in: view, options: opts)
        FYBNative.destroy(ad)
        ad.bind(to: v)
        _ = ad.callToActionText
    }
    func bannerDidFailToLoad(_ id: String, withError err: Error) {}
    func interstitialDidFailToShow(_ id: String, withError err: Error, impressionData: FYBImpressionData) {}
    func rewardedDidFailToShow(_ id: String, withError err: Error, impressionData: FYBImpressionData) {}
}
""",
            )
            res = subprocess.run(["bash", str(VERIFY_TTFI_IOS), str(root)], capture_output=True, text=True)
            self.assertNotEqual(res.returncode, 0)
            out = res.stdout + res.stderr
            self.assertIn("Missing mandatory `-ObjC`", out)
            self.assertIn("IPHONEOS_DEPLOYMENT_TARGET=14.0 < 15.0", out)
            self.assertIn("Silent Swift bridging trap `bannerDidFailToLoad`", out)
            self.assertIn("Silent Swift bridging trap `interstitialDidFailToShow`", out)
            self.assertIn("Silent Swift bridging trap `rewardedDidFailToShow`", out)
            self.assertIn("Wrong Swift method `FYBBanner.showBanner", out)
            self.assertIn("Wrong enum `FYBLogLevel`", out)
            self.assertIn("Wrong protocol `FYBMediationDelegate`", out)
            self.assertIn("Outdated/non-existent `FYBNative.destroy", out)
            self.assertIn("Outdated/non-existent `.callToActionText`", out)


class TestMaintenanceTooling(unittest.TestCase):
    def test_bump_sdk_version_dry_run(self):
        res = subprocess.run(
            ["python3", str(REPO_ROOT / "scripts" / "bump_sdk_version.py"), "--sdk", "3.69.0", "--dry-run"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
        self.assertIn("DRY RUN", res.stdout)
        self.assertIn("3.68.1 -> 3.69.0", res.stdout)

    def test_bump_sdk_version_single_platform_scoped(self):
        res = subprocess.run(
            ["python3", str(REPO_ROOT / "scripts" / "bump_sdk_version.py"), "--android", "3.69.0", "--dry-run"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, msg=res.stdout + res.stderr)
        self.assertIn("scripts/build_single_file.py (android)", res.stdout)
        self.assertNotIn("scripts/build_single_file.py (ios)", res.stdout)
        self.assertNotIn("fairbid-ios-integration", res.stdout)


if __name__ == "__main__":
    unittest.main()
