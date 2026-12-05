#!/bin/sh
# Build, install and open a note in the simulator. Usage: ./run.sh [path/to/note.md]
set -e
cd "$(dirname "$0")"
[ -f .local.env ] && . ./.local.env
export DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer
# The iPhone 17e simulator of the newest iOS (the last one in the list). Set SIM to use another one.
SIM=${SIM:-$(xcrun simctl list devices available | grep "iPhone 17e (" | tail -1 | grep -oE "[0-9A-F-]{36}")}
xcodegen generate >/dev/null
xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination "id=$SIM" -derivedDataPath build build > build/log.txt 2>&1 || { grep -E "error:" build/log.txt | sort -u; exit 1; }
xcrun simctl terminate "$SIM" com.maxpaulus.Markdowner 2>/dev/null || true
xcrun simctl install "$SIM" build/Build/Products/Debug-iphonesimulator/Markdowner.app
if [ -n "$1" ]; then xcrun simctl launch "$SIM" com.maxpaulus.Markdowner -openPath "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
else xcrun simctl launch "$SIM" com.maxpaulus.Markdowner; fi
