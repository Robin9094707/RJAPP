#!/usr/bin/env python3
"""Verify the shipped IPA, including compiled app icon and the embedded widgets."""
from pathlib import Path
import plistlib
import zipfile
import re

root=Path(__file__).resolve().parents[1]
with zipfile.ZipFile(root/'RJ-Love-unsigned.ipa') as archive:
    names=archive.namelist()
    app='Payload/RJ Love.app/'
    info=plistlib.loads(archive.read(app+'Info.plist'))
    project=(root/'project.yml').read_text()
    version=re.search(r'MARKETING_VERSION: "([^"]+)"',project).group(1)
    build=re.search(r'CURRENT_PROJECT_VERSION: "([^"]+)"',project).group(1)
    assert info['CFBundleShortVersionString']==version
    assert info['CFBundleVersion']==build
    import json
    quips=json.loads(archive.read(app+'Duftsprueche.json'))
    assert len(quips)==400 and len({q['id'] for q in quips})==400, 'Offline quips missing'
    assert app+'Assets.car' in names, 'Compiled image resources missing'
    assert info['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName']=='AppIcon', 'Primary app icon missing'
    assert any(n.startswith(app+'AppIcon') and n.endswith('.png') for n in names), 'Device icon files missing'
    assert app+'PrivacyInfo.xcprivacy' in names, 'Privacy manifest missing'
    extension=plistlib.loads(archive.read(app+'PlugIns/RJLoveWidgets.appex/Info.plist'))
    assert extension['CFBundleIdentifier']=='de.rj.love.widgets'
    assert extension['CFBundleShortVersionString']==version
    assert extension['CFBundleVersion']==build
    scenes = info['UIApplicationSceneManifest']['UISceneConfigurations']
    external = scenes['UIWindowSceneSessionRoleExternalDisplayNonInteractive'][0]
    assert external['UISceneDelegateClassName'].endswith('.LoveExternalSceneDelegate'), 'AirPlay scene missing'
    assert 'audio' in info.get('UIBackgroundModes', []), 'Native Plex background playback mode missing'
    assert 'push-to-talk' in info.get('UIBackgroundModes', []), 'Push-to-Talk background mode missing'
    notifications=plistlib.loads(archive.read(app+'PlugIns/RJLoveNotifications.appex/Info.plist'))
    assert notifications['CFBundleIdentifier']=='de.rj.love.notifications' and notifications['CFBundleVersion']==build
    share=plistlib.loads(archive.read(app+'PlugIns/RJLoveShare.appex/Info.plist'))
    assert share['CFBundleIdentifier']=='de.rj.love.share' and share['CFBundleVersion']==build
    preview=plistlib.loads(archive.read(app+'PlugIns/RJLoveChatPreview.appex/Info.plist'))
    assert preview['CFBundleIdentifier']=='de.rj.love.chatpreview' and preview['CFBundleVersion']==build
    siri=plistlib.loads(archive.read(app+'PlugIns/RJLoveSiri.appex/Info.plist'))
    assert siri['CFBundleIdentifier']=='de.rj.love.siri' and siri['CFBundleVersion']==build and siri['NSExtension']['NSExtensionAttributes']['IntentsSupported']==['INSendMessageIntent'], 'Siri extension wrong'
    watch=plistlib.loads(archive.read(app+'Watch/RJLoveWatch.app/Info.plist'))
    assert (watch['CFBundleIdentifier'],watch['WKCompanionAppBundleIdentifier'])==('de.rj.love.watchkitapp','de.rj.love') and watch['CFBundleVersion']==build and watch['CFBundleShortVersionString']==version
    faces=plistlib.loads(archive.read(app+'Watch/RJLoveWatch.app/PlugIns/RJLoveWatchWidgets.appex/Info.plist'))
    assert faces['CFBundleIdentifier']=='de.rj.love.watchkitapp.widgets' and faces['CFBundleVersion']==build
    assert info.get('NSAppleMusicUsageDescription'), 'Apple Music purpose missing'
    assert app+'rj-alarm.caf' in names, 'Alarm tone missing'
    # 3.0 removed the whole-app Face ID lock; since 9.0 Face ID may only guard private diary pages (opt-in).
    assert 'NSFaceIDUsageDescription' not in info or 'Tagebuch' in info['NSFaceIDUsageDescription'], 'In-app Face ID lock still declared'
    assert info.get('NSCameraUsageDescription') and info.get('NSRemindersFullAccessUsageDescription')
    assert info.get('NSPhotoLibraryUsageDescription'), 'Photo-library privacy purpose missing'
    assert info.get('NSMicrophoneUsageDescription'), 'Microphone purpose missing'
print(f'IPA verified: version {version} ({build}), compiled app icon, resources, microphone purpose and widget extension.')

