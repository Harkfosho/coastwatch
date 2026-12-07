#!/usr/bin/env bash
# Runs every test suite on an iOS simulator: the CoastwatchKit package tests,
# then the app's unit and UI tests. Usage: scripts/test.sh ["iPhone 17"]
set -euo pipefail
cd "$(dirname "$0")/.."

SIMULATOR="${1:-iPhone 17}"
DESTINATION="platform=iOS Simulator,name=${SIMULATOR}"
DERIVED_DATA="build/DerivedData"

echo "▸ CoastwatchKit package tests"
(cd CoastwatchKit && xcodebuild test \
  -scheme CoastwatchKit-Package \
  -destination "$DESTINATION" \
  -derivedDataPath "../$DERIVED_DATA/Package" \
  -quiet)

echo "▸ App unit and UI tests"
xcodebuild test \
  -project Coastwatch.xcodeproj \
  -scheme Coastwatch \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED_DATA" \
  -quiet
