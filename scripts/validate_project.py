#!/usr/bin/env python3
"""Structural validation only; iOS compilation must run in Xcode on macOS."""
from __future__ import annotations
import json
import argparse
from pathlib import Path
import plistlib
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


class OpenStepParser:
    def __init__(self, content: str):
        # This generator only emits // comments. Quoted strings use JSON syntax.
        pattern = re.compile(r'\s+|//[^\n]*|"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,]+')
        self.tokens = [m.group() for m in pattern.finditer(content) if not m.group().isspace() and not m.group().startswith('//')]
        self.position = 0

    def take(self, expected: str | None = None) -> str:
        token = self.tokens[self.position]
        self.position += 1
        if expected is not None:
            assert token == expected, f"Expected {expected!r}, got {token!r}"
        return token

    def value(self):
        token = self.take()
        if token == '{':
            result = {}
            while self.tokens[self.position] != '}':
                key = self.take(); key = json.loads(key) if key.startswith('"') else key
                assert key not in result, f"Duplicate key: {key}"
                self.take('='); result[key] = self.value(); self.take(';')
            self.take('}'); return result
        if token == '(':
            result = []
            while self.tokens[self.position] != ')':
                result.append(self.value())
                if self.tokens[self.position] != ')': self.take(',')
            self.take(')'); return result
        return json.loads(token) if token.startswith('"') else token


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sideload', action='store_true')
    args = parser.parse_args()
    path = ROOT / 'ShixuCalendar.xcodeproj/project.pbxproj'
    parser = OpenStepParser(path.read_text(encoding='utf-8'))
    project = parser.value()
    assert parser.position == len(parser.tokens), 'Trailing project tokens'
    objects = project['objects']
    root = objects[project['rootObject']]
    targets = {objects[i]['name']: objects[i] for i in root['targets']}
    assert set(targets) == {'ShixuCalendar', 'ShixuWidgets', 'ShixuCalendarTests', 'ShixuCalendarUITests'}
    for obj in objects.values():
        if obj.get('isa') == 'PBXFileReference' and obj.get('sourceTree') == 'SOURCE_ROOT':
            assert (ROOT / obj['path']).exists(), 'Missing source/resource: ' + obj['path']
    def sources(target: str) -> set[str]:
        phases = [objects[i] for i in targets[target]['buildPhases']]
        phase = next(p for p in phases if p['isa'] == 'PBXSourcesBuildPhase')
        return {objects[objects[i]['fileRef']]['path'] for i in phase['files']}
    expected_app = {p.relative_to(ROOT).as_posix() for p in (ROOT / 'ShixuCalendar').rglob('*.swift')}
    expected_widget = {p.relative_to(ROOT).as_posix() for p in (ROOT / 'ShixuWidgets').rglob('*.swift')} | {p for p in expected_app if '/Shared/' in p}
    expected_tests = {p.relative_to(ROOT).as_posix() for p in (ROOT / 'ShixuCalendarTests').rglob('*.swift')}
    expected_ui_tests = {p.relative_to(ROOT).as_posix() for p in (ROOT / 'ShixuCalendarUITests').rglob('*.swift')}
    assert sources('ShixuCalendar') == expected_app, 'App source membership is stale; rerun generate_project.py'
    assert sources('ShixuWidgets') == expected_widget, 'Widget source membership is stale'
    assert sources('ShixuCalendarTests') == expected_tests, 'Test source membership is stale'
    assert sources('ShixuCalendarUITests') == expected_ui_tests, 'UI test source membership is stale'
    resource_phase = next(objects[i] for i in targets['ShixuCalendar']['buildPhases'] if objects[i]['isa'] == 'PBXResourcesBuildPhase')
    resource_paths = {objects[objects[i]['fileRef']]['path'] for i in resource_phase['files']}
    for holiday_file in (ROOT / 'ShixuCalendar/Resources/Holidays').glob('*'):
        if holiday_file.is_file():
            assert holiday_file.relative_to(ROOT).as_posix() in resource_paths, 'Holiday data missing from app bundle: ' + holiday_file.name
    assert targets['ShixuCalendarUITests']['productType'] == 'com.apple.product-type.bundle.ui-testing'
    for config_id in objects[targets['ShixuCalendarUITests']['buildConfigurationList']]['buildConfigurations']:
        assert objects[config_id]['buildSettings']['TEST_TARGET_NAME'] == 'ShixuCalendar'
    for target in targets.values():
        for config_id in objects[target['buildConfigurationList']]['buildConfigurations']:
            settings = objects[config_id]['buildSettings']
            assert settings['IPHONEOS_DEPLOYMENT_TARGET'] == '17.0'
            for key in ('INFOPLIST_FILE', 'CODE_SIGN_ENTITLEMENTS'):
                if key in settings:
                    assert (ROOT / settings[key]).is_file(), 'Missing configuration: ' + settings[key]
                    with (ROOT / settings[key]).open('rb') as file: configuration = plistlib.load(file)
                    if key == 'INFOPLIST_FILE':
                        for required in ('CFBundleName', 'CFBundleIdentifier', 'CFBundleExecutable', 'CFBundlePackageType', 'CFBundleShortVersionString', 'CFBundleVersion'):
                            assert isinstance(configuration.get(required), str) and configuration[required].strip(), f'Missing or empty {required}: {settings[key]}'
    embeds = [objects[i] for i in targets['ShixuCalendar']['buildPhases'] if objects[i]['isa'] == 'PBXCopyFilesBuildPhase']
    if args.sideload:
        assert not embeds and not targets['ShixuCalendar']['dependencies'], 'Sideload must not embed or build Widget extensions'
        for config_id in objects[targets['ShixuCalendar']['buildConfigurationList']]['buildConfigurations']:
            settings = objects[config_id]['buildSettings']
            assert 'SHIXU_SIDELOAD' in settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS']
            assert plistlib.loads((ROOT / settings['CODE_SIGN_ENTITLEMENTS']).read_bytes()) == {}
            assert plistlib.loads((ROOT / settings['INFOPLIST_FILE']).read_bytes()).get('CKSharingSupported') is False
    else:
        assert len(embeds) == 1
        embed = embeds[0]
        assert embed['dstSubfolderSpec'] == '13' and len(embed['files']) == 1
        embedded = objects[objects[embed['files'][0]]['fileRef']]
        assert embedded['path'] == 'ShixuWidgets.appex'
    scheme = ET.parse(ROOT / 'ShixuCalendar.xcodeproj/xcshareddata/xcschemes/ShixuCalendar.xcscheme')
    for reference in scheme.iter('BuildableReference'):
        assert reference.attrib['BlueprintIdentifier'] in objects
    assert {r.attrib['BlueprintName'] for r in scheme.findall('.//TestableReference/BuildableReference')} == {'ShixuCalendarTests', 'ShixuCalendarUITests'}
    ET.parse(ROOT / 'ShixuCalendar.xcodeproj/project.xcworkspace/contents.xcworkspacedata')
    print(f'Project structure passed: {len(objects)} objects, {len(expected_app)} app / {len(expected_widget)} widget / {len(expected_tests)} unit test / {len(expected_ui_tests)} UI test source memberships, plist configurations, widget embedding and shared scheme.')


if __name__ == '__main__':
    main()
