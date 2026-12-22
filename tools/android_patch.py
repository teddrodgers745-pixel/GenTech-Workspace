#!/usr/bin/env python3
# Copyright (c) 2026 Minkail. All rights reserved.
"""Idempotent patch of the freshly generated android/ platform.

Runs in CI after `flutter create`. Performs:
  1. INTERNET permission + app label in AndroidManifest.xml;
  2. applicationId -> app.gentech.workspace;
  3. full rewrite of res/values/styles.xml and res/values-night/styles.xml
     so windowBackground and windowSplashScreenBackground are #101012
     (warm charcoal, matches the in-app splash).

Use --rustore only in a clean, separate build directory. Invalid store
configuration fails the build instead of silently publishing a preview.
"""

import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP_LABEL = "GenTech Workspace"
APPLICATION_ID = "app.gentech.workspace"
SPLASH_BG = "#101012"

# Разрешения, добавляемые в AndroidManifest.xml (идемпотентно).
PERMISSIONS = (
    "android.permission.INTERNET",
    "android.permission.RECORD_AUDIO",
)

STYLES_TEMPLATE = """<?xml version="1.0" encoding="utf-8"?>
<!-- Patched by tools/android_patch.py: warm charcoal splash background. -->
<resources>
    <style name="LaunchTheme" parent="@android:style/{launch_parent}">
        <item name="android:windowBackground">{bg}</item>
        <item name="android:windowSplashScreenBackground">{bg}</item>
        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher</item>
        <item name="android:forceDarkAllowed">false</item>
        <item name="android:windowFullscreen">false</item>
        <item name="android:windowLayoutInDisplayCutoutMode">shortEdges</item>
    </style>
    <style name="NormalTheme" parent="@android:style/{normal_parent}">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
"""


def patch_manifest() -> None:
    path = ROOT / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    if not path.exists():
        print("android_patch: manifest not found, skip")
        return
    text = path.read_text(encoding="utf-8")
    for perm in PERMISSIONS:
        if perm not in text:
            text = text.replace(
                "<application",
                f'<uses-permission android:name="{perm}"/>\n    <application',
                1,
            )
    text = re.sub(
        r'android:label="[^"]*"',
        f'android:label="{APP_LABEL}"',
        text,
        count=1,
    )
    # Device-bound Keystore keys do not follow Auto Backup or device transfer.
    for attr, resource in (
        ("fullBackupContent", "workspace_backup"),
        ("dataExtractionRules", "workspace_transfer"),
    ):
        value = f'android:{attr}="@xml/{resource}"'
        if f"android:{attr}=" in text:
            text = re.sub(rf'android:{attr}="[^"]*"', value, text, count=1)
        else:
            text = text.replace("<application", f"<application {value}", 1)
    xml = path.parent / "res" / "xml"
    xml.mkdir(parents=True, exist_ok=True)
    exclusions = "".join(
        f'    <exclude domain="sharedpref" path="{name}.xml"/>\n'
        for name in ("FlutterSecureStorage", "FlutterSecureKeyStorage")
    )
    (xml / "workspace_backup.xml").write_text(
        f"<full-backup-content>\n{exclusions}</full-backup-content>\n",
        encoding="utf-8",
    )
    (xml / "workspace_transfer.xml").write_text(
        "<data-extraction-rules>\n"
        f"  <cloud-backup>\n{exclusions}  </cloud-backup>\n"
        f"  <device-transfer>\n{exclusions}  </device-transfer>\n"
        "</data-extraction-rules>\n",
        encoding="utf-8",
    )
    path.write_text(text, encoding="utf-8")
    print("android_patch: manifest patched (permissions + label)")


def patch_application_id() -> None:
    for name in ("build.gradle", "build.gradle.kts"):
        path = ROOT / "android" / "app" / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        text, n = re.subn(
            r'applicationId(\s*(?:=\s*)?)("[^"]*")',
            rf'applicationId\1"{APPLICATION_ID}"',
            text,
            count=1,
        )
        if n:
            path.write_text(text, encoding="utf-8")
            print(f"android_patch: applicationId -> {APPLICATION_ID}")
        else:
            print(f"android_patch: applicationId not found in {name}, skip")
        return
    print("android_patch: app/build.gradle not found, skip")


def patch_styles() -> None:
    variants = {
        "values": ("Theme.Light.NoTitleBar", "Theme.Light.NoTitleBar"),
        "values-night": ("Theme.Black.NoTitleBar", "Theme.Black.NoTitleBar"),
    }
    for folder, (launch_parent, normal_parent) in variants.items():
        path = ROOT / "android" / "app" / "src" / "main" / "res" / folder / "styles.xml"
        if not path.exists():
            print(f"android_patch: {path} not found, skip")
            continue
        content = STYLES_TEMPLATE.format(
            launch_parent=launch_parent,
            normal_parent=normal_parent,
            bg=SPLASH_BG,
        )
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        print(f"android_patch: {folder}/styles.xml rewritten (bg {SPLASH_BG})")


def configure_rustore(root, config):
    """Only for an isolated store build, never a normal test APK."""
    app_id = config.get("RUSTORE_CONSOLE_ID", "")
    monthly = config.get("RUSTORE_MONTHLY", "")
    yearly = config.get("RUSTORE_YEARLY", "")
    if (not re.fullmatch(r"[1-9][0-9]*", app_id) or monthly == yearly or
            not all(re.fullmatch(r"[A-Za-z0-9_.-]+", sku) for sku in (monthly, yearly))):
        raise ValueError("Require console ID and distinct monthly and yearly product IDs")
    main = root / "android/app/src/main"
    manifest = main / "AndroidManifest.xml"
    xml = manifest.read_text()
    if 'android:name="console_app_id_value"' not in xml:
        if '</activity>' not in xml or '</application>' not in xml:
            raise ValueError("Missing Android application or activity")
        xml = xml.replace('</activity>', '''    <meta-data android:name="flutter_deeplinking_enabled" android:value="false"/>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="@string/gentech_pay_scheme"/>
            </intent-filter>
        </activity>''', 1).replace('</application>', '''    <meta-data android:name="console_app_id_value" android:value="@string/gentech_console_id"/>
        <meta-data android:name="sdk_pay_scheme_value" android:value="@string/gentech_pay_scheme"/>
    </application>''', 1)
    gradle = root / 'android/app/build.gradle.kts'
    build, n = re.subn(r'minSdk\s*=\s*(?:flutter\.minSdkVersion|24)\b',
                       'minSdk = maxOf(24, flutter.minSdkVersion)', gradle.read_text())
    if not n and 'minSdk = maxOf(24, flutter.minSdkVersion)' not in build:
        raise ValueError("Check minSdk >= 24")
    pub = root / "pubspec.yaml"
    deps = pub.read_text()
    if '  flutter_rustore_pay: 11.3.0' not in deps:
        if 'flutter_rustore_pay:' in deps or '\ndependencies:\n' not in deps:
            raise ValueError("Unexpected dependencies")
        deps = deps.replace('\ndependencies:\n', '\ndependencies:\n  flutter_rustore_pay: 11.3.0\n', 1)
    adapter = (ROOT / 'tools/rustore_pay.dart.in').read_text()
    adapter = adapter.replace('@MONTHLY@', monthly).replace('@YEARLY@', yearly)
    (main / 'res/values/rustore.xml').write_text(f'''<resources>
    <string name="gentech_console_id" translatable="false">{app_id}</string>
    <string name="gentech_pay_scheme" translatable="false">gentechpay{app_id}</string>
</resources>
''')
    manifest.write_text(xml)
    gradle.write_text(build)
    pub.write_text(deps)
    (root / 'lib/core/access/billing_factory.dart').write_text(adapter)


def main() -> None:
    patch_manifest()
    patch_application_id()
    patch_styles()
    if "--rustore" in sys.argv:
        configure_rustore(ROOT, os.environ)
    elif "flutter_rustore_pay:" in (ROOT / "pubspec.yaml").read_text():
        raise ValueError("Use a clean checkout for a preview build")
    print("android_patch: done")


if __name__ == "__main__":
    main()
