#!/usr/bin/env bash
# Runs every test suite on an iOS simulator: the CoastwatchKit package tests,
# then the app's unit and UI tests. Usage: scripts/test.sh ["<simulator name>"]
# With no name, it uses the first iPhone on the newest installed iOS runtime,
# skipping foldables (iPhone Duo), whose closed posture has a smaller screen.
set -euo pipefail
cd "$(dirname "$0")/.."

newest_iphone() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
devices = json.load(sys.stdin)["devices"]
def version(runtime):
    return [int(n) for n in re.findall(r"\d+", runtime.rsplit("iOS", 1)[-1])]
for runtime in sorted((r for r in devices if ".iOS-" in r), key=version, reverse=True):
    for device in devices[runtime]:
        if device["name"].startswith("iPhone") and "Duo" not in device["name"]:
            print(device["udid"], device["name"], sep="\t")
            sys.exit(0)
sys.exit("No available iPhone simulator. Install an iOS runtime in Xcode > Settings > Components.")
'
}

if [[ $# -gt 0 ]]; then
  DESTINATION="platform=iOS Simulator,name=$1"
  echo "▸ Simulator: $1"
else
  IFS=$'\t' read -r UDID NAME < <(newest_iphone) || true
  [[ -n "${UDID:-}" ]] || exit 1
  DESTINATION="platform=iOS Simulator,id=${UDID}"
  echo "▸ Simulator: ${NAME} (${UDID})"
fi
DERIVED_DATA="build/DerivedData"

echo "▸ Remote flag file matches the bundled flags"
python3 -I - Config/flags.json Shared/FeatureFlags.json <<'PY'
import json, sys
remote, bundled = (json.load(open(path)) for path in sys.argv[1:3])
if not all(isinstance(value, bool) for value in remote.values()):
    sys.exit("Config/flags.json: every value must be true or false")
expected = set(bundled) | {"alertsKillSwitch"}
if set(remote) != expected:
    sys.exit(f"Config/flags.json keys differ from Shared/FeatureFlags.json: missing {sorted(expected - set(remote))}, extra {sorted(set(remote) - expected)}")
PY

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
