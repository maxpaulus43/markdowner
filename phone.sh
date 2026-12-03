#!/bin/sh
# Build, install and start the app on the phone (same Wi-Fi or cable). Usage: ./phone.sh
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer
PHONE=${PHONE:-00000000-0000000000000000}
xcodegen generate >/dev/null
xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination "id=$PHONE" -derivedDataPath build -allowProvisioningUpdates build > build/device.txt 2>&1 || { grep -E "error" build/device.txt | sort -u; exit 1; }
xcrun devicectl device install app --device "$PHONE" build/Build/Products/Debug-iphoneos/Markdowner.app >/dev/null
xcrun devicectl device process launch --device "$PHONE" com.maxpaulus.Markdowner
