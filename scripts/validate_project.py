#!/usr/bin/env python3
"""Structural validation only; iOS compilation must run in Xcode on macOS."""
from __future__ import annotations
import json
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
    path = ROOT / 'ShixuCalendar.xcodeproj/project.pbxproj'
    parser = OpenStepParser(path.read_text(encoding='utf-8'))
    project = parser.value()
    assert parser.position == len(parser.tokens), 'Trailing project tokens'
    objects = project['objects']
    root = objects[project['rootObject']]
    targets = {objects[i]['name']: objects[i] for i in root['targets']}
    assert set(targets) == {'ShixuCalendar', 'ShixuWidgets', 'ShixuCalendarTests'}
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
    assert sources('ShixuCalendar') == expected_app, 'App source membership is stale; rerun generate_project.py'
    assert sources('ShixuWidgets') == expected_widget, 'Widget source membership is stale'
    assert sources('ShixuCalendarTests') == expected_tests, 'Test source membership is stale'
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
    embed = next(objects[i] for i in targets['ShixuCalendar']['buildPhases'] if objects[i]['isa'] == 'PBXCopyFilesBuildPhase')
    assert embed['dstSubfolderSpec'] == '13' and len(embed['files']) == 1
    embedded = objects[objects[embed['files'][0]]['fileRef']]
    assert embedded['path'] == 'ShixuWidgets.appex'
    scheme = ET.parse(ROOT / 'ShixuCalendar.xcodeproj/xcshareddata/xcschemes/ShixuCalendar.xcscheme')
    for reference in scheme.iter('BuildableReference'):
        assert reference.attrib['BlueprintIdentifier'] in objects
    ET.parse(ROOT / 'ShixuCalendar.xcodeproj/project.xcworkspace/contents.xcworkspacedata')
    print(f'Project structure passed: {len(objects)} objects, {len(expected_app)} app / {len(expected_widget)} widget / {len(expected_tests)} test source memberships, plist configurations, widget embedding and shared scheme.')


if __name__ == '__main__':
    main()
