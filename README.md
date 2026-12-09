# Coastwatch

**San Diego beach conditions and nearby earthquakes, in one iOS app.**

Coastwatch combines NOAA tide predictions, Open-Meteo wave and weather forecasts, and USGS earthquake data. It scores each hour of the day from 0 to 100 and highlights the best time to go to the beach. It works offline, warns about nearby earthquakes and very low daylight tides, counts down to low tide in a Live Activity, comes with Home Screen widgets and Siri shortcuts, and is available in English and Spanish, Siri included.

[![CI](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![iOS 27+](https://img.shields.io/badge/iOS-27%2B-blue) ![No app dependencies](https://img.shields.io/badge/app%20dependencies-0-brightgreen) ![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)

| Beaches | Beach detail | Detail (dark) | Quakes | Quake map | Settings (dark) |
| --- | --- | --- | --- | --- | --- |
| ![Beaches](docs/screenshots/beaches-light.png) | ![Detail](docs/screenshots/detail-light.png) | ![Detail dark](docs/screenshots/detail-dark.png) | ![Quakes](docs/screenshots/quakes-light.png) | ![Map](docs/screenshots/map-light.png) | ![Settings dark](docs/screenshots/settings-dark.png) |

## Features

- **Beach score and best window.** Every daylight hour is scored from tide height, wave size and wind, for example "Best today: 9 AM–5 PM · Low tide · Light wind".
- **Swell.** Swell height, period and the compass direction it comes from, with an arrow. When the forecast has no swell data, the overall wave height and direction are shown instead.
- **Interactive tide chart.** Drag along the curve to read the height at any time. Night hours are shaded, the best window is highlighted, and highs and lows are labelled. With VoiceOver, you can hear the curve as an Audio Graph.
- **Earthquakes near San Diego.** Browse them as a list or on a map, filter by magnitude and time, and open any quake for details.
- **Nearby-quake alerts.** Get a notification when an earthquake above your chosen magnitude happens within your chosen distance.
- **Low-tide alerts.** Get a notification up to a day ahead of a low tide below your chosen height (−0.15 m by default) at your chosen beach, but only when it falls in daylight, which is when tide pools are worth visiting. Tapping it opens that beach.
- **Low-tide Live Activity.** Start a countdown to the next low tide from a beach's page. It appears on the Lock Screen and in the Dynamic Island and ends itself 30 minutes after the low.
- **Widgets.** A configurable Home Screen and Lock Screen widget shows the tides for a beach you pick, and a second widget switches between your favorite beaches with its arrow buttons, without opening the app.
- **Siri and Shortcuts, in English and Spanish.** Ask "Next tide at La Jolla Shores", "Best beach time" or "Any earthquakes nearby", or, in Spanish, "Próxima marea en La Jolla Shores en Coastwatch".
- **Nearest beach.** Sort beaches by distance from where you are. Everything else works without location access.
- **Works offline.** When there's no connection, Coastwatch shows the last data it downloaded and when it was updated.
- **Accessible.** Supports Dynamic Type up to the largest accessibility sizes, VoiceOver, and dark mode.

## Getting started

Requires Xcode 27 or later. The app runs on iOS 27 and later. There are no API keys or other setup steps.

```bash
git clone https://github.com/Harkfosho/coastwatch.git
cd coastwatch
open Coastwatch.xcodeproj
```

Then run the **Coastwatch** scheme on an iPhone simulator.

To run on a device, choose your team under Signing & Capabilities for the app and widget targets, and change the bundle identifiers and the App Group (`group.dev.harkirat.coastwatch`) to ones your team owns. The App Group is set in both `.entitlements` files in `Config/` and in `AppGroup.identifier`.

**Demo mode.** Launch with the `-ui-testing` argument (Edit Scheme › Run › Arguments) to use recorded API responses and a clock fixed at noon on 6 Dec 2026. This is the data shown in the screenshots, and it needs no network.

## Testing

```bash
scripts/test.sh                            # everything, on iPhone 18 Pro Max
scripts/test.sh "iPhone 17e"               # or any iPhone simulator (snapshot tests then fail by design)
SNAPSHOT_RECORD=1 scripts/test.sh          # re-record the snapshot references after a UI change
swift test --package-path CoastwatchKit    # core logic only, on macOS
```

| Suite | Covers | Tests |
| --- | --- | --- |
| `CoastwatchCoreTests` | Caching and offline fallback, the disk store, request building and parsing for each API (including NOAA errors returned with HTTP 200 and responses without swell data), scoring, daylight-saving changes, quake and low-tide alert rules, the beach switcher, and bundled and remote feature flags | 60 |
| `CoastwatchTests` | The four view models, the low-tide countdown, both alert checkers, the background refresh and its remote kill switch, and deep links, all using protocol fakes with no network | 35 |
| `ScreenSnapshotTests` (in `CoastwatchTests`) | Beaches, Beach detail, Quakes and Settings in light and dark mode, at the default and the largest Dynamic Type size: 16 reference images | 4 |
| `CoastwatchUITests` | Beach detail, favorites, sorting by distance, the quakes flow, feature flags, and the Spanish UI | 7 |

The unit and snapshot tests use Swift Testing and the UI tests use XCTest. Snapshot references in `SnapshotReferences/` are recorded on iPhone 18 Pro Max and compared with 98% perceptual precision; on any other simulator the snapshot tests stop with a message naming the right one. `scripts/test.sh` also checks that `Config/flags.json` lists the same flags as the bundled defaults. GitHub Actions runs the full suite on every push and pull request.

## Architecture

```mermaid
flowchart TB
    subgraph App["Coastwatch app (SwiftUI, @Observable, MainActor)"]
        Views["Views<br/>Beaches · Detail · Quakes · Settings"]
        VMs["View models<br/>BeachList · BeachDetail · Quakes · Settings"]
        Env["AppEnvironment<br/>(composition root: live / UI-test / preview)"]
        Intents["App Intents + Shortcuts<br/>(English, Spanish)"]
        Alerts["AlertRefresh<br/>quake + low-tide checkers<br/>(BGAppRefresh + notifications)"]
        Live["LiveActivityController<br/>(ActivityKit)"]
    end
    Widget["Widget extension<br/>tide widget · beach switcher<br/>low-tide Live Activity"]

    subgraph Kit["CoastwatchKit (local Swift package, no UI)"]
        Forecast["BeachForecastService<br/>+ BeachWindowScorer"]
        Repos["Repositories (protocols)<br/>Tide · Marine · Weather · Quake"]
        Loader["CachedLoader<br/>per-key expiry, stale fallback"]
        Store["CacheStore<br/>Disk (App Group) · InMemory"]
        HTTP["HTTPClient protocol<br/>URLSession · Fixture"]
        Flags["FeatureFlagResolver<br/>bundled JSON + remote snapshot<br/>+ overrides, kill switch"]
    end

    Views --> VMs --> Env
    VMs --> Forecast
    VMs --> Repos
    Intents --> Forecast
    Widget --> Forecast
    Alerts --> Repos
    Alerts -.-> Flags
    VMs --> Live -.-> Widget
    Forecast --> Repos --> Loader --> Store
    Repos --> HTTP
    VMs -.-> Flags
    Widget -.-> Flags

    HTTP --> NOAA[(NOAA CO-OPS)]
    HTTP --> OM[(Open-Meteo)]
    HTTP --> USGS[(USGS)]
    HTTP --> GH[(Config/flags.json<br/>on GitHub)]
```

| Folder | Contents |
| --- | --- |
| `CoastwatchKit/` | A local Swift package with everything that isn't UI: models, networking, caching, repositories, scoring and feature flags. The app, the widget and the App Intents all use it. |
| `Coastwatch/` | The SwiftUI app: one folder per feature, each with its view model, plus App Intents, the background alert checks and the Live Activity controller. |
| `CoastwatchWidget/` | The widget extension: the tide widget, the beach-switcher widget and the low-tide Live Activity. |
| `Shared/` | Code and resources used by both the app and the widget: formatting, feature-flag defaults, the switch-beach intent, the Live Activity attributes and string catalogs. |
| `Config/` | Info.plist, entitlements, and `flags.json`, the remote feature-flag file the app downloads. |
| `SnapshotReferences/` | The reference images for the snapshot tests. |

### How it works

- **MVVM.** View models are `@MainActor @Observable` classes that get their dependencies through their initializers. `AppEnvironment` builds the dependencies once, for the live app, UI tests or SwiftUI previews.
- **Repositories.** Each data source is a protocol (`TideRepository`, `MarineRepository`, `WeatherRepository`, `QuakeRepository`) with a NOAA, Open-Meteo or USGS implementation. They all make requests through a single `HTTPClient` protocol, which tests and demo mode replace with recorded responses.
- **Offline-first caching.** `CachedLoader` decides how long each response stays fresh: 24 hours for tide predictions, 1 hour for marine and weather forecasts, and 10 minutes for earthquakes. When a request fails, it returns the last saved response and marks it as out of date. Responses are stored in the App Group container, so the widget and Siri reuse what the app has already downloaded.
- **Independent data sources.** A beach report keeps a separate result for each source. If the marine forecast is unavailable, the app still shows tides and a score based on wind alone.
- **Beach score.** `BeachWindowScorer` weights waves at 40%, wind at 30% and tide at 30%. Waves of 0.6 m or less and wind of 10 km/h or less score best, and tide is scored relative to the day's range. The best window is the run of consecutive daylight hours scoring 60 or more with the highest average score.
- **Feature flags, local and remote.** Defaults ship in `FeatureFlags.json`. The app also downloads `Config/flags.json` from this repository's `main` branch through the same cached loader (at most once an hour), and its values win over the bundled ones; when it can't be fetched or decoded, the last good copy or the bundled defaults are used. Settings and launch arguments such as `-flag.quakesTab NO` override both. The remote file can also set `alertsKillSwitch`, which pauses every alert even if a local override turns alerts on, and Settings then says that alerts are paused. The widget and Siri read the same saved snapshot through the App Group.
- **Alerts.** One background refresh task (`AlertRefresh`) fetches the remote flags and then runs the quake and low-tide checks, so `BGTaskSchedulerPermittedIdentifiers` lists a single task. The low-tide check uses NOAA's predicted lows and the day's sunrise and sunset, looks 24 hours ahead, and remembers which lows it has already announced.
- **Live Activity.** `ActivityKit` sits behind a `LiveActivityControlling` protocol so the beach detail view model can be tested with a fake. The countdown uses `Text(timerInterval:)`, so it keeps ticking without updates from the app.
- **Testable time.** Every date comes from an injected `DateProviding` clock, so cache expiry, scoring and relative times are deterministic in tests.
- **Concurrency.** The project builds in the Swift 6 language mode with strict concurrency checking and warnings treated as errors. The cache stores are actors and the repositories are `Sendable` structs.
- **No third-party code in the app.** The app and widget use only Apple frameworks: SwiftUI, Swift Charts, MapKit, WidgetKit, ActivityKit, App Intents, Core Location, BackgroundTasks and UserNotifications. The test target alone uses [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing).

## Roadmap

- Show the swell on the widgets and the Live Activity.
- More San Diego beaches, and tide stations for each.
- Snapshot tests for the widgets and the Live Activity.

## Data sources

- Tides: [NOAA CO-OPS](https://tidesandcurrents.noaa.gov), public domain.
- Marine and weather forecasts: [Open-Meteo.com](https://open-meteo.com), licensed under CC BY 4.0.
- Earthquakes: [USGS Earthquake Hazards Program](https://earthquake.usgs.gov), public domain.

## Disclaimer

Coastwatch's information is not for navigation, swimming safety or emergency decisions. Always check official sources and lifeguard guidance.

## License

[MIT](LICENSE)
