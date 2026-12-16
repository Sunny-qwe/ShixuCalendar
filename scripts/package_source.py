#!/usr/bin/env python3
"""Package the complete Xcode handoff without caches, builds or tool binaries."""
from pathlib import Path
import hashlib
import json
import zipfile

ROOT = Path(__file__).resolve().parents[1]
EXCLUDE = {'.git', '.DS_Store', '__pycache__', '.pytest_cache', 'vendor', 'build', 'dist', 'DerivedData', 'xcuserdata', 'output', 'report_work'}


def main():
    output = ROOT / 'dist'
    output.mkdir(exist_ok=True)
    files = sorted(p for p in ROOT.rglob('*') if p.is_file() and not any(part in EXCLUDE for part in p.relative_to(ROOT).parts) and p.suffix != '.pyc' and p.name != 'crop-review.jpg')
    manifest = {}
    archive = output / 'ShixuCalendar-iOS-source.zip'
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as bundle:
        for path in files:
            name = path.relative_to(ROOT).as_posix()
            data = path.read_bytes()
            manifest[name] = hashlib.sha256(data).hexdigest()
            bundle.writestr('ShixuCalendar/' + name, data)
        bundle.writestr('ShixuCalendar/SOURCE-MANIFEST.json', json.dumps(manifest, ensure_ascii=False, indent=2).encode('utf-8'))
    with zipfile.ZipFile(archive) as bundle:
        assert bundle.testzip() is None, 'Archive CRC check failed'
        for name, expected in manifest.items():
            assert hashlib.sha256(bundle.read('ShixuCalendar/' + name)).hexdigest() == expected, name
    summary = {'archive': archive.name, 'files': len(files), 'bytes': archive.stat().st_size, 'sha256': hashlib.sha256(archive.read_bytes()).hexdigest()}
    (output / 'package.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()
