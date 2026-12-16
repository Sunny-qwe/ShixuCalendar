#!/usr/bin/env python3
"""Publish verified CI artifacts; installation signing stays on the user's computer."""
import hashlib
import json
import mimetypes
import os
from pathlib import Path
import re
import urllib.error
import urllib.parse
import urllib.request


def main():
    tag = os.environ['RELEASE_TAG']
    assert re.fullmatch(r'v[0-9]+[.][0-9]+[.][0-9]+(?:-[A-Za-z0-9.-]+)?', tag), 'Invalid release tag'
    repository = os.environ['GITHUB_REPOSITORY']
    commit = os.environ['GITHUB_SHA']
    base = 'https://api.github.com/repos/' + repository
    headers = {'Authorization': 'Bearer ' + os.environ['GITHUB_TOKEN'], 'Accept': 'application/vnd.github+json',
               'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'ShixuCalendar-release'}

    def request(path, method='GET', body=None):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(base + path, data=data, method=method, headers={**headers, 'Content-Type': 'application/json'})
        with urllib.request.urlopen(req, timeout=60) as response:
            return json.load(response)

    assets = Path('dist')
    checksums = assets / 'SHA256SUMS.txt'
    assert checksums.is_file()
    files = []
    for line in checksums.read_text(encoding='utf-8').splitlines():
        expected, name = line.split(maxsplit=1)
        name = name.lstrip('*')
        assert Path(name).name == name, 'Unexpected asset path'
        path = assets / name
        assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, 'Asset hash mismatch: ' + name
        files.append(path)
    assert any(p.suffix == '.ipa' for p in files) and any(p.suffix == '.zip' for p in files)
    metadata = json.loads((assets / 'BUILD-INFO.json').read_text(encoding='utf-8'))
    assert metadata['commit'] == commit and metadata['platform'] == 'iPhoneOS'
    files.append(checksums)
    try:
        existing_tag = request('/git/ref/tags/' + urllib.parse.quote(tag, safe=''))
    except urllib.error.HTTPError as error:
        if error.code != 404: raise
    else:
        target = existing_tag['object']
        while target['type'] == 'tag': target = request('/git/tags/' + target['sha'])['object']
        assert target['sha'] == commit, 'Existing tag points at a different commit'
    try:
        release = request('/releases/tags/' + urllib.parse.quote(tag, safe=''))
    except urllib.error.HTTPError as error:
        if error.code != 404: raise
        release = None
    if release is not None:
        assert release['draft'], 'Published releases are immutable here; choose a new version'
    notes = Path('docs/RELEASE_NOTES.md').read_text(encoding='utf-8')
    notes += f'\n\n验证工作流：https://github.com/{repository}/actions/runs/{os.environ["GITHUB_RUN_ID"]}\n\n提交：`{commit}`\n'
    settings = {'tag_name': tag, 'target_commitish': commit, 'name': tag + ' · 时序 Calendar 自签安装包',
                'body': notes, 'draft': True, 'prerelease': '-' in tag}
    if release is None: release = request('/releases', 'POST', settings)
    else: release = request('/releases/' + str(release['id']), 'PATCH', settings)
    # Only unpublished draft assets may be replaced after a partial workflow retry.
    for asset in release.get('assets', []):
        req = urllib.request.Request(base + '/releases/assets/' + str(asset['id']), method='DELETE', headers=headers)
        with urllib.request.urlopen(req, timeout=60): pass
    upload_base = release['upload_url'].split('{', 1)[0]
    for path in files:
        url = upload_base + '?name=' + urllib.parse.quote(path.name)
        req = urllib.request.Request(url, data=path.read_bytes(), method='POST',
            headers={**headers, 'Content-Type': mimetypes.guess_type(path.name)[0] or 'application/octet-stream'})
        with urllib.request.urlopen(req, timeout=120) as response:
            asset = json.load(response)
        assert asset['state'] == 'uploaded' and asset['size'] == path.stat().st_size
        print('Uploaded:', path.name, asset['size'])
    release = request('/releases/' + str(release['id']), 'PATCH', {'draft': False})
    print('Published:', release['html_url'])
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as summary:
            summary.write(f'Published [{tag}]({release["html_url"]}) with validated device IPA, source and SHA-256 checksums.\n')


if __name__ == '__main__':
    main()
