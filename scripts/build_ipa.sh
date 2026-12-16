#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CALENDAR_TAG="${RELEASE_TAG:-v1.0.0}"
if [[ ! "$CALENDAR_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?$ ]]; then
  echo 'Release tag must be vMAJOR.MINOR.PATCH, optionally with a prerelease suffix.' >&2
  exit 1
fi
CALENDAR_VERSION="${CALENDAR_TAG#v}"
CALENDAR_VERSION="${CALENDAR_VERSION%%-*}"
python3 scripts/generate_project.py --sideload
python3 scripts/validate_project.py --sideload
xcodebuild -project ShixuCalendar.xcodeproj -scheme ShixuCalendar \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/DeviceDerivedData -archivePath build/ShixuCalendar-Sideload.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  MARKETING_VERSION="$CALENDAR_VERSION" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" archive
python3 scripts/package_ipa.py \
  --app build/ShixuCalendar-Sideload.xcarchive/Products/Applications/ShixuCalendar.app \
  --output "dist/ShixuCalendar-${CALENDAR_TAG#v}-Sideload-unsigned.ipa"
cp docs/SIDELOAD.md dist/SIDELOAD.md
# The source archive opens the standard App + Widget project by default.
python3 scripts/generate_project.py
python3 scripts/package_source.py
(cd dist && shasum -a 256 *.ipa *.zip *.md *.json > SHA256SUMS.txt)
