#!/usr/bin/env python3
from pathlib import Path
import json
import plistlib
import sys


ROOT = Path(__file__).resolve().parents[1]
REQUIRED = [
    ".github/workflows/build-ios.yml",
    "project.yml",
    "App/Info.plist",
    "App/RJLove.entitlements",
    "WidgetExtension/Info.plist",
    "WidgetExtension/RJLoveWidgets.entitlements",
    "ShareExtension/Info.plist",
    "ShareExtension/RJLoveShare.entitlements",
    "ChatPreview/Info.plist",
    "ChatPreview/RJLoveChatPreview.entitlements",
    "SiriExtension/Info.plist",
    "SiriExtension/RJLoveSiri.entitlements",
    "NotificationExtension/RJLoveNotifications.entitlements",
    "WatchApp/Info.plist",
    "WatchApp/RJLoveWatch.entitlements",
    "WatchApp/Resources/PrivacyInfo.xcprivacy",
    "WatchWidgets/Info.plist",
    "WatchWidgets/RJLoveWatchWidgets.entitlements",
    "Backend/rj_love_server.py",
    "App/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
]


def fail(message: str) -> None:
    print(f"VALIDATION ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


for relative in REQUIRED:
    if not (ROOT / relative).is_file():
        fail(f"missing {relative}")

for relative in [
    "App/Info.plist",
    "App/RJLove.entitlements",
    "WidgetExtension/Info.plist",
    "WidgetExtension/RJLoveWidgets.entitlements",
    "ShareExtension/Info.plist",
    "ShareExtension/RJLoveShare.entitlements",
    "ChatPreview/Info.plist",
    "ChatPreview/RJLoveChatPreview.entitlements",
    "SiriExtension/Info.plist",
    "SiriExtension/RJLoveSiri.entitlements",
    "App/Resources/PrivacyInfo.xcprivacy",
    "WatchApp/Info.plist",
    "WatchApp/RJLoveWatch.entitlements",
    "WatchApp/Resources/PrivacyInfo.xcprivacy",
    "WatchWidgets/Info.plist",
    "WatchWidgets/RJLoveWatchWidgets.entitlements",
]:
    try:
        with (ROOT / relative).open("rb") as handle:
            plistlib.load(handle)
    except Exception as exc:
        fail(f"invalid plist {relative}: {exc}")

try:
    json.loads((ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json").read_text())
except Exception as exc:
    fail(f"invalid app icon Contents.json: {exc}")

project = (ROOT / "project.yml").read_text()
workflow = (ROOT / ".github/workflows/build-ios.yml").read_text()
for expected in ["de.rj.love", "de.rj.love.widgets", "de.rj.love.share", "de.rj.love.siri", "de.rj.love.watchkitapp", 'iOS: "26.1"', "RJLoveWidgets"]:
    if expected not in project:
        fail(f"project.yml missing {expected}")
for expected in ["workflow_dispatch", "CODE_SIGNING_ALLOWED=NO", "RJ-Love-unsigned.ipa", "RJ-Love-build.log"]:
    if expected not in workflow:
        fail(f"workflow missing {expected}")



# Keep versioned release package and GitHub artifact naming in sync.
import re
version_match = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', project)
if version_match is None:
    fail("missing MARKETING_VERSION in project.yml")
app_version = version_match.group(1)
build_match = re.search(r'CURRENT_PROJECT_VERSION:\s*"(\d+)"', project)
if not build_match or f"manifest['build'] == {build_match.group(1)}" not in workflow:
    fail("workflow build number does not match project.yml")
if not (ROOT / f"RELEASE-{app_version}.md").is_file():
    fail("release notes are missing")
package_name = f"RJ-Love-{app_version}-Komplettpaket.zip"
packager = (ROOT / "Scripts/package_release.py").read_text()
if package_name not in packager or package_name not in workflow:
    fail(f"release artifact path mismatch: {package_name}")
if f"RJ-Love-{app_version}-Komplettpaket" not in workflow:
    fail("artifact label does not match app version")

for path in ROOT.rglob("*"):
    if not path.is_file() or path.suffix not in {".swift", ".yml", ".md", ".plist"}:
        continue
    content = path.read_text(errors="ignore")
    if "/Users/" in content or "C:\\Users\\" in content:
        fail(f"local absolute path in {path.relative_to(ROOT)}")

import struct
icons = ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset"
for item in json.loads((icons / "Contents.json").read_text())["images"]:
    path = icons / item["filename"]
    if not path.is_file():
        fail("missing app icon " + path.name)
    data = path.read_bytes()
    expected = round(float(item["size"].split("x")[0]) * float(item.get("scale", "1x").replace("x", "")))
    if data[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", data[16:24]) != (expected, expected):
        fail("incorrect app icon dimensions " + path.name)
if {tuple(a["value"] for a in item.get("appearances", [])) for item in json.loads((icons / "Contents.json").read_text())["images"]} != {(), ("dark",), ("tinted",)}:
    fail("app icon needs a normal, a dark and a tinted version")
# Every picture of the page "App-Symbol" has to be drawn, previewed and named in the project.
named = set(project.split("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES:")[1].split('"')[1].split())
offered = {"Icon-" + part.split('"')[0] for part in (ROOT / "App/Views/AppIconPage.swift").read_text().split('.init(id: "')[1:]}
assets = icons.parent
if named != offered or named != {p.stem for p in assets.glob("Icon-*.appiconset")} or any(not (assets / f"IconPreview-{name[5:]}.imageset").is_dir() for name in named):
    fail("alternate app icons differ between page, assets and project.yml")
if "buildPhase: resources" not in project:
    fail("App resources must be an explicit source with resource build phase")
with (ROOT / "App/Info.plist").open("rb") as handle:
    info = plistlib.load(handle)
    for key in ("NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription", "NSCameraUsageDescription", "NSAppleMusicUsageDescription"):
        if not info.get(key): fail(key + " purpose missing")

# Apple refuses these words in the texts of App Intents, but only after the upload (ITMS-90626).
import re
for path in ROOT.rglob("*.swift"):
    text = path.read_text()
    if "import AppIntents" not in text: continue
    for words in re.findall(r'(?:LocalizedStringResource\s*=\s*|IntentDescription\(|@Parameter\(title:\s*|requestValueDialog:\s*|shortTitle:\s*|phrases:\s*\[)"((?:[^"\\\\]|\\\\.)*)"', text):
        if re.search(r"siri|iphone|ipad|apple", words, re.I): fail(f"App Intent text in {path.name} must not mention Apple names: {words}")

print("RJ Love project validation passed.")
