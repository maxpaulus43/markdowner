#!/bin/sh
# Build, install and start the app on the phone (same Wi-Fi or cable). Usage: ./phone.sh
# .local.env (not in git) gives PHONE (device id) and DEVELOPMENT_TEAM (Apple team id).
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer
[ -f .local.env ] && . ./.local.env
PHONE=${PHONE:?Set PHONE to the device id (xcrun devicectl list devices), in .local.env or before the command}
xcodegen generate >/dev/null
xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination "id=$PHONE" -derivedDataPath build -allowProvisioningUpdates build > build/device.txt 2>&1 || { grep -E "error" build/device.txt | sort -u; exit 1; }
xcrun devicectl device install app --device "$PHONE" build/Build/Products/Debug-iphoneos/Markdowner.app >/dev/null
xcrun devicectl device process launch --device "$PHONE" com.maxpaulus.Markdowner
