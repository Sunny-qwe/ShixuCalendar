"""Static project checks usable on Windows; these do not replace xcodebuild."""
from pathlib import Path
import json
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools/vendor'))


def main():
    from tree_sitter import Language, Parser
    import tree_sitter_swift
    parser = Parser(Language(tree_sitter_swift.language()))
    problems = []
    swift = list((ROOT / 'ShixuCalendar').rglob('*.swift')) + list((ROOT / 'ShixuWidgets').rglob('*.swift')) + list((ROOT / 'ShixuCalendarTests').rglob('*.swift'))
    for path in swift:
        source = path.read_bytes()
        tree = parser.parse(source)
        nodes = [tree.root_node]
        while nodes:
            node = nodes.pop()
            if node.type == 'ERROR' or node.is_missing:
                row, col = node.start_point
                problems.append(f'{path.relative_to(ROOT)}:{row + 1}:{col + 1} Swift syntax {node.type}: {source[node.start_byte:node.end_byte].decode("utf-8")[:180]}')
            nodes.extend(reversed(node.children))
    for path in list((ROOT / 'Config').glob('*.plist')) + list((ROOT / 'Config').glob('*.entitlements')) + list((ROOT / 'ShixuCalendar').rglob('*.xcprivacy')):
        try:
            with path.open('rb') as handle:
                plistlib.load(handle)
        except Exception as error:
            problems.append(f'{path.relative_to(ROOT)}: {error}')
    assets = ROOT / 'ShixuCalendar/Resources/Assets.xcassets'
    for path in assets.rglob('Contents.json'):
        data = json.loads(path.read_text(encoding='utf-8'))
        for image in data.get('images', []):
            if image.get('filename') and not (path.parent / image['filename']).exists():
                problems.append(f'Missing asset: {path.parent / image["filename"]}')
    project = ROOT / 'ShixuCalendar.xcodeproj/project.pbxproj'
    if project.exists():
        text = project.read_text(encoding='utf-8')
        for path in swift:
            if path.name not in text:
                problems.append(f'Not in Xcode project: {path.relative_to(ROOT)}')
        definitions = re.findall(r'^\s*([A-F0-9]{24}) /\* .*? \*/ = \{', text, re.MULTILINE)
        if len(definitions) != len(set(definitions)):
            problems.append('Duplicate PBX object IDs')
    else:
        problems.append('Xcode project is missing')
    for message in problems:
        print(message)
    print(f'Checked {len(swift)} Swift files, asset references, plists, and project source coverage: {len(problems)} problem(s).')
    return 1 if problems else 0


if __name__ == '__main__':
    raise SystemExit(main())
