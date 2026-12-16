#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo '需要 macOS 和完整 Xcode。请先在 Xcode > Settings > Locations 选择 Command Line Tools。' >&2
  exit 1
fi
python3 scripts/generate_project.py "$@"
xcodebuild -list -project ShixuCalendar.xcodeproj
CALENDAR_DEVICE_ID="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; data=json.load(sys.stdin); devices=[d for runtime,values in data["devices"].items() if "iOS" in runtime for d in values if d.get("isAvailable") and "iPhone" in d["name"]]; print(next((d["udid"] for d in devices if d["state"]=="Booted"), devices[0]["udid"] if devices else ""))')"
if [ -z "$CALENDAR_DEVICE_ID" ]; then
  echo '未找到 iPhone 模拟器。请在 Xcode Settings > Components 下载 iOS 17 或更新模拟器。' >&2
  exit 1
fi
xcodebuild -project ShixuCalendar.xcodeproj -scheme ShixuCalendar -destination "platform=iOS Simulator,id=$CALENDAR_DEVICE_ID" -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
xcodebuild -project ShixuCalendar.xcodeproj -scheme ShixuCalendar -destination "platform=iOS Simulator,id=$CALENDAR_DEVICE_ID" -derivedDataPath build/DerivedData -resultBundlePath "build/TestResults-$(date +%Y%m%d-%H%M%S).xcresult" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
