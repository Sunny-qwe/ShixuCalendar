#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
shopt -s nullglob
for CALENDAR_RESULT in build/*.xcresult; do
  CALENDAR_RESULT_NAME="$(basename "$CALENDAR_RESULT" .xcresult)"
  xcrun xcresulttool export attachments --path "$CALENDAR_RESULT" --output-path "build/screenshots/$CALENDAR_RESULT_NAME"
done
