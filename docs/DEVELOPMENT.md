# Development

## Getting started

Requires Xcode 27 or later. The app runs on iOS 27 and later. There are no API keys or other setup steps.

```bash
git clone https://github.com/Harkfosho/coastwatch.git
cd coastwatch
open Coastwatch.xcodeproj
```

Then run the **Coastwatch** scheme on an iPhone simulator.

To run on a device, choose your team under Signing & Capabilities for the app and widget targets, and change the bundle identifiers and the App Group (`group.app.coastwatch`) to ones your team owns. The App Group is set in both `.entitlements` files in `Config/` and in `AppGroup.identifier`.

## Testing

```bash
scripts/test.sh                            # everything, on iPhone 18 Pro Max
scripts/test.sh "iPhone 17e"               # or any iPhone simulator (snapshot tests then fail by design)
SNAPSHOT_RECORD=1 scripts/test.sh          # re-record the snapshot references after a UI change
swift test --package-path CoastwatchKit    # core logic only, on macOS
```

| Suite | Covers | Tests |
| --- | --- | --- |
| `CoastwatchCoreTests` | Caching and offline fallback, the disk store, request building and parsing for each API (including NOAA errors returned with HTTP 200 and responses without swell data), scoring for each activity, weather alerts and rip current parsing, safety limits, the beach ranking, the week outlook, the tide pool planner and its sun times, plans to share, daylight-saving changes, quake and low-tide alert rules, the beach switcher, and bundled and remote feature flags | 117 |
| `CoastwatchTests` | The five view models, the low-tide countdown, both alert checkers, tide pool reminders, the shared plan's text and picture, the background refresh and its remote kill switch, and deep links, all using protocol fakes with no network | 73 |
| `ScreenSnapshotTests` (in `CoastwatchTests`) | Beaches, Beach detail, the week outlook, the tide pool planner, the shared plan, Quakes and Settings in light and dark mode, at the default and the largest Dynamic Type size: 28 reference images | 7 |
| `CoastwatchUITests` | Beach detail, the week outlook, choosing an activity, filtering, favorites, sorting by distance, the tide pool planner, sharing a plan, the quakes flow, feature flags, and the Spanish UI | 16 |

The unit and snapshot tests use Swift Testing and the UI tests use XCTest. Snapshot references in `SnapshotReferences/` are recorded on iPhone 18 Pro Max and compared with 98% perceptual precision; on any other simulator the snapshot tests stop with a message naming the right one. Recording reports every snapshot as a failure ("Record mode is on") even when the write succeeds—review the changed PNGs before committing. `scripts/test.sh` also checks that `Config/flags.json` lists the same flags as the bundled defaults. GitHub Actions runs the full suite on every push and pull request.

Feature-flag overrides appear in Settings only in Debug builds so UI tests can toggle them. Launch arguments such as `-flag.quakesTab NO` work in any configuration.

## Demo mode

Launch with the `-ui-testing` argument (Edit Scheme › Run › Arguments) to use recorded API responses and a clock fixed at noon on 6 Dec 2026. This is the data shown in the screenshots, and it needs no network.
