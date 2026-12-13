#!/usr/bin/env bash
# Builds a signed App Store archive and exports an .ipa. It never uploads: to submit, open the
# archive in Xcode Organizer (Distribute App) or send the .ipa with Transporter.
# Usage: scripts/release.sh            # runs scripts/test.sh first, then archives and exports
#        SKIP_TESTS=1 scripts/release.sh
# Raise CURRENT_PROJECT_VERSION in the Xcode project before every upload to App Store Connect.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="build/release"
ARCHIVE="$OUT/Coastwatch.xcarchive"

if [[ "${SKIP_TESTS:-0}" != "1" ]]; then
  echo "▸ Tests"
  scripts/test.sh
fi

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archive"
xcodebuild archive \
  -project Coastwatch.xcodeproj \
  -scheme Coastwatch \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -derivedDataPath "$OUT/DerivedData" \
  -allowProvisioningUpdates \
  -quiet

echo "▸ Export (App Store signing)"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$OUT/export" \
  -exportOptionsPlist scripts/ExportOptions.plist \
  -allowProvisioningUpdates \
  -quiet

IPA=$(find "$OUT/export" -name "*.ipa" | head -1)
[[ -n "$IPA" ]] || { echo "No .ipa was exported" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleShortVersionString" "$ARCHIVE/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleVersion" "$ARCHIVE/Info.plist")
echo "▸ Done: $IPA (version $VERSION, build $BUILD)"
