#!/usr/bin/env python3
"""Validate a device archive and package a local-only app for user re-signing."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    output = args.output.resolve()
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    assert info.get('CFBundleSupportedPlatforms') == ['iPhoneOS'], 'Simulator apps cannot be used for self-signing'
    assert info.get('CFBundlePackageType') == 'APPL'
    assert info.get('CKSharingSupported') is False, 'Expected local-only build'
    assert not (app / 'PlugIns').exists(), 'Self-signing build must not embed extensions'
    assert not list(app.rglob('embedded.mobileprovision')), "Do not ship someone else's provisioning profile"
    executable = app / info['CFBundleExecutable']
    architectures = subprocess.check_output(['xcrun', 'lipo', '-archs', str(executable)], text=True).strip()
    assert 'arm64' in architectures.split(), architectures
    build_info = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(executable)], text=True)
    assert re.search(r'platform\s+IOS\b', build_info) and 'IOSSIMULATOR' not in build_info, build_info
    holiday_source = Path(__file__).resolve().parents[1] / 'ShixuCalendar/Resources/Holidays'
    holiday_files = sorted(p for p in holiday_source.iterdir() if p.is_file())
    assert holiday_files, 'Holiday source data is missing'
    for source in holiday_files:
        bundled = app / source.name
        assert bundled.is_file(), 'Holiday resource missing from device app: ' + source.name
        assert hashlib.sha256(bundled.read_bytes()).digest() == hashlib.sha256(source.read_bytes()).digest(), 'Holiday resource differs from source: ' + source.name
    holiday_catalog = json.loads((app / 'holiday-catalog.json').read_text(encoding='utf-8'))
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='shixu-ipa-') as directory:
        payload = Path(directory) / 'Payload'
        payload.mkdir()
        shutil.copytree(app, payload / app.name, symlinks=True)
        subprocess.run(['ditto', '-c', '-k', '--keepParent', str(payload), str(output)], check=True)
    with zipfile.ZipFile(output) as bundle:
        assert bundle.testzip() is None, 'IPA CRC validation failed'
        assert f'Payload/{app.name}/Info.plist' in bundle.namelist()
        assert f'Payload/{app.name}/{info["CFBundleExecutable"]}' in bundle.namelist()
    metadata = {
        'artifact': output.name, 'sha256': hashlib.sha256(output.read_bytes()).hexdigest(),
        'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'],
        'bundle_id': info['CFBundleIdentifier'], 'minimum_ios': info['MinimumOSVersion'],
        'platform': 'iPhoneOS', 'architectures': architectures, 'configuration': 'Release',
        'variant': 'Sideload (local-only)', 'signed_for_installation': False,
        'cloudkit': False, 'widgets': False, 'physical_device_install_tested': False,
        'holiday_resources_verified': len(holiday_files),
        'holiday_years': [holiday_catalog['startYear'], holiday_catalog['endYear']],
        'holiday_countries': len(holiday_catalog['countries']),
        'commit': os.environ.get('GITHUB_SHA', ''),
        'xcode': subprocess.check_output(['xcodebuild', '-version'], text=True).strip(),
    }
    (output.parent / 'BUILD-INFO.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(metadata, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
