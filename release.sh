#!/bin/sh
# Build the App Store package. Usage: ./release.sh          (build only)
#                                     ./release.sh upload   (build, then send to App Store Connect)
# Before each upload: raise CURRENT_PROJECT_VERSION in project.yml. Apple refuses the same number two times.
set -e
cd "$(dirname "$0")"
[ -f .local.env ] && . ./.local.env
export DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer
xcodegen generate >/dev/null
rm -rf build/Markdowner.xcarchive
xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build -archivePath build/Markdowner.xcarchive -allowProvisioningUpdates archive > build/archive.txt 2>&1 \
  || { grep -E "error" build/archive.txt | sort -u; exit 1; }
echo "Archive: build/Markdowner.xcarchive"
[ "$1" = upload ] || exit 0
cat > build/ExportOptions.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath build/Markdowner.xcarchive -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates
