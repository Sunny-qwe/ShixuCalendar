#!/usr/bin/env python3
"""Use the iPhone 13 Pro screen size for the layout regression suite."""
import json
import subprocess
import sys


def simctl(*arguments):
    return subprocess.check_output(['xcrun', 'simctl', *arguments], text=True).strip()


def main():
    runtimes = [runtime for runtime in json.loads(simctl('list', 'runtimes', '-j'))['runtimes']
                if runtime.get('isAvailable') and '.iOS-' in runtime['identifier']
                and int(runtime['version'].split('.')[0]) >= 17]
    if not runtimes:
        raise SystemExit('Install an iOS 17 or newer simulator runtime in Xcode Settings > Components.')
    runtime = max(runtimes, key=lambda item: tuple(int(part) for part in item['version'].split('.')))
    device_type = 'com.apple.CoreSimulator.SimDeviceType.iPhone-13-Pro'
    devices = json.loads(simctl('list', 'devices', 'available', '-j'))['devices'].get(runtime['identifier'], [])
    device = next((item for item in devices if item.get('deviceTypeIdentifier') == device_type), None)
    udid = device['udid'] if device else simctl('create', 'Shixu iPhone 13 Pro', device_type, runtime['identifier'])
    print('Layout test device: iPhone 13 Pro, 390 x 844 pt, ' + runtime['name'] + ', ' + udid, file=sys.stderr)
    print(udid)


if __name__ == '__main__':
    main()
