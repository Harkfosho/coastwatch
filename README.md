# Coastwatch

**San Diego beach conditions and nearby earthquakes, in one iOS app.**

Coastwatch combines NOAA tide predictions, Open-Meteo wave and weather forecasts, and USGS earthquake data. It scores each hour of the day from 0 to 100 and highlights the best time to go to the beach. It works offline, comes with a Home Screen widget and Siri shortcuts, and is available in English and Spanish.

[![CI](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![iOS 27+](https://img.shields.io/badge/iOS-27%2B-blue) ![No dependencies](https://img.shields.io/badge/dependencies-0-brightgreen) ![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)

| Beaches | Beach detail | Detail (dark) | Quakes | Quake map | Settings (dark) |
| --- | --- | --- | --- | --- | --- |
| ![Beaches](docs/screenshots/beaches-light.png) | ![Detail](docs/screenshots/detail-light.png) | ![Detail dark](docs/screenshots/detail-dark.png) | ![Quakes](docs/screenshots/quakes-light.png) | ![Map](docs/screenshots/map-light.png) | ![Settings dark](docs/screenshots/settings-dark.png) |

## Features

- **Beach score and best window.** Every daylight hour is scored from tide height, wave size and wind, for example "Best today: 9 AM–5 PM · Low tide · Light wind".
- **Interactive tide chart.** Drag along the curve to read the height at any time. Night hours are shaded, the best window is highlighted, and highs and lows are labelled. With VoiceOver, you can hear the curve as an Audio Graph.
- **Earthquakes near San Diego.** Browse them as a list or on a map, filter by magnitude and time, and open any quake for details.
- **Nearby-quake alerts.** Get a notification when an earthquake above your chosen magnitude happens within your chosen distance.
- **Widget and Siri.** A Home Screen and Lock Screen widget shows the tides for a beach you pick. Ask Siri for "Next tide at La Jolla Shores", "Best beach time" or "Any earthquakes nearby".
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
scripts/test.sh                            # everything, on the newest iPhone simulator
scripts/test.sh "iPhone 17e"               # or any iPhone simulator you have installed
swift test --package-path CoastwatchKit    # core logic only, on macOS
```

| Suite | Covers | Tests |
| --- | --- | --- |
| `CoastwatchCoreTests` | Caching and offline fallback, the disk store, request building and parsing for each API (including NOAA errors returned with HTTP 200), scoring, daylight-saving changes, alert rules, feature flags | 40 |
| `CoastwatchTests` | The four view models, the quake alert checker, and deep links, all using protocol fakes with no network | 24 |
| `CoastwatchUITests` | Beach detail, favorites, sorting by distance, the quakes flow, feature flags, and the Spanish UI | 7 |

The unit tests use Swift Testing and the UI tests use XCTest. GitHub Actions runs the full suite on every push and pull request.

## Architecture

```mermaid
flowchart TB
    subgraph App["Coastwatch app (SwiftUI, @Observable, MainActor)"]
        Views["Views<br/>Beaches · Detail · Quakes · Settings"]
        VMs["View models<br/>BeachList · BeachDetail · Quakes · Settings"]
        Env["AppEnvironment<br/>(composition root: live / UI-test / preview)"]
        Intents["App Intents + Shortcuts"]
        Alerts["QuakeAlertChecker<br/>(BGAppRefresh + notifications)"]
    end
    Widget["Widget extension<br/>(AppIntentConfiguration)"]

    subgraph Kit["CoastwatchKit (local Swift package, no UI)"]
        Forecast["BeachForecastService<br/>+ BeachWindowScorer"]
        Repos["Repositories (protocols)<br/>Tide · Marine · Weather · Quake"]
        Loader["CachedLoader<br/>per-key expiry, stale fallback"]
        Store["CacheStore<br/>Disk (App Group) · InMemory"]
        HTTP["HTTPClient protocol<br/>URLSession · Fixture"]
        Flags["FeatureFlagResolver<br/>bundled JSON + overrides"]
    end

    Views --> VMs --> Env
    VMs --> Forecast
    VMs --> Repos
    Intents --> Forecast
    Widget --> Forecast
    Alerts --> Repos
    Forecast --> Repos --> Loader --> Store
    Repos --> HTTP
    VMs -.-> Flags
    Widget -.-> Flags

    HTTP --> NOAA[(NOAA CO-OPS)]
    HTTP --> OM[(Open-Meteo)]
    HTTP --> USGS[(USGS)]
```

| Folder | Contents |
| --- | --- |
| `CoastwatchKit/` | A local Swift package with everything that isn't UI: models, networking, caching, repositories, scoring and feature flags. The app, the widget and the App Intents all use it. |
| `Coastwatch/` | The SwiftUI app: one folder per feature, each with its view model, plus App Intents and the background alert checker. |
| `CoastwatchWidget/` | The widget extension. |
| `Shared/` | Code and resources used by both the app and the widget: formatting, feature-flag defaults and string catalogs. |

### How it works

- **MVVM.** View models are `@MainActor @Observable` classes that get their dependencies through their initializers. `AppEnvironment` builds the dependencies once, for the live app, UI tests or SwiftUI previews.
- **Repositories.** Each data source is a protocol (`TideRepository`, `MarineRepository`, `WeatherRepository`, `QuakeRepository`) with a NOAA, Open-Meteo or USGS implementation. They all make requests through a single `HTTPClient` protocol, which tests and demo mode replace with recorded responses.
- **Offline-first caching.** `CachedLoader` decides how long each response stays fresh: 24 hours for tide predictions, 1 hour for marine and weather forecasts, and 10 minutes for earthquakes. When a request fails, it returns the last saved response and marks it as out of date. Responses are stored in the App Group container, so the widget and Siri reuse what the app has already downloaded.
- **Independent data sources.** A beach report keeps a separate result for each source. If the marine forecast is unavailable, the app still shows tides and a score based on wind alone.
- **Beach score.** `BeachWindowScorer` weights waves at 40%, wind at 30% and tide at 30%. Waves of 0.6 m or less and wind of 10 km/h or less score best, and tide is scored relative to the day's range. The best window is the run of consecutive daylight hours scoring 60 or more with the highest average score.
- **Feature flags.** Defaults ship in `FeatureFlags.json` and can be overridden in Settings or with launch arguments such as `-flag.quakesTab NO`. Flags are read through a `FeatureFlagSource` protocol, so a remote source can be added later without changing the screens that use them.
- **Testable time.** Every date comes from an injected `DateProviding` clock, so cache expiry, scoring and relative times are deterministic in tests.
- **Concurrency.** The project builds in the Swift 6 language mode with strict concurrency checking and warnings treated as errors. The cache stores are actors and the repositories are `Sendable` structs.
- **No third-party dependencies.** Only Apple frameworks: SwiftUI, Swift Charts, MapKit, WidgetKit, App Intents, Core Location, BackgroundTasks and UserNotifications.

## Roadmap

- Snapshot tests for every screen at the largest Dynamic Type size, in light and dark mode.
- Remote feature flags, including a switch to turn off alerts.
- Swell direction, and alerts for very low tides during daylight.
- An interactive widget that can switch between beaches.
- A Live Activity that counts down to the next low tide.
- Spanish Siri phrases. The app, widget and Siri responses are already in Spanish.

## Data sources

- Tides: [NOAA CO-OPS](https://tidesandcurrents.noaa.gov), public domain.
- Marine and weather forecasts: [Open-Meteo.com](https://open-meteo.com), licensed under CC BY 4.0.
- Earthquakes: [USGS Earthquake Hazards Program](https://earthquake.usgs.gov), public domain.

## Disclaimer

Coastwatch's information is not for navigation, swimming safety or emergency decisions. Always check official sources and lifeguard guidance.

## License

[MIT](LICENSE)
