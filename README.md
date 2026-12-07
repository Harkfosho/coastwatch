# Coastwatch

**San Diego beach conditions and nearby earthquakes, in one SwiftUI app.**

Coastwatch combines NOAA tide predictions, Open-Meteo wave and weather forecasts, and USGS earthquake data. It gives each hour of the day a 0–100 beach score and highlights the best time to go. It works offline, includes a Home Screen widget and Siri shortcuts, and is fully localized in English and Spanish.

[![CI](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![iOS 18+](https://img.shields.io/badge/iOS-18%2B-blue) ![No dependencies](https://img.shields.io/badge/dependencies-0-brightgreen)

| Beaches | Beach detail | Detail (dark) | Quakes | Quake map | Settings (dark) |
| --- | --- | --- | --- | --- | --- |
| ![Beaches](docs/screenshots/beaches-light.png) | ![Detail](docs/screenshots/detail-light.png) | ![Detail dark](docs/screenshots/detail-dark.png) | ![Quakes](docs/screenshots/quakes-light.png) | ![Map](docs/screenshots/map-light.png) | ![Settings dark](docs/screenshots/settings-dark.png) |

## What it does

- **Beach score and best window.** Each daylight hour is scored from tide height, wave size, wind and daylight, for example "Best today: 9 AM–5 PM · Low tide · Light wind".
- **Interactive tide chart.** Built with Swift Charts. Drag along the curve to read the height at any time. Night hours are shaded, the best window is highlighted, and highs and lows are labelled. VoiceOver users can *hear* the curve through an Audio Graph.
- **Earthquakes near San Diego.** A list or a MapKit map, with magnitude and time filters and a detail sheet for each quake.
- **Nearby-quake alerts.** A background refresh checks for new earthquakes and sends a local notification for ones over your chosen magnitude within your chosen radius.
- **Widget and Siri.** A Home Screen and Lock Screen widget shows a configurable beach. App Intents answer "Next tide at La Jolla Shores", "Best beach time" and "Any earthquakes nearby".
- **Nearest beach.** The beach list can sort by distance using the async CoreLocation APIs, and still works if you decline location access.
- **Works offline.** Every response is cached with its own expiry. When the network is down, the app shows the last good data with an "Offline · showing data from 9:00 AM" label.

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

- **CoastwatchKit** holds everything that isn't UI: models, networking, caching, repositories, scoring and flags. The app, the widget and App Intents share it, and its 40 tests also run with `swift test` on a Mac.
- **One seam to the network.** Every repository depends on `HTTPClient`. Tests use stubs, and UI tests and SwiftUI previews use `FixtureHTTPClient`, which serves API responses recorded on 6 Dec 2026.
- **View models** are `@MainActor @Observable` classes that receive their dependencies through initializers. `AppEnvironment` builds the dependency graph once, in live, UI-test or preview mode.

## Key design choices and trade-offs

| Choice | Why | Trade-off |
| --- | --- | --- |
| **Zero third-party dependencies** | Every line is readable here, so there's nothing to vet, update or keep in sync with Xcode releases. | I wrote a small Codable layer by hand instead of using a client SDK. With three simple REST endpoints, that's the right size. |
| **Cache policy lives in the loader, not the store** | `CachedLoader` decides freshness per key: tides 24 h (they're astronomical predictions), forecasts 1 h, quakes 10 min. The store just saves bytes. | An expired entry is never deleted on read, so it can be served as `.staleCache` when offline. Clearing is explicit, from Settings. |
| **Each source fails on its own** | `BeachReport` holds a `Result` per source, so a marine-API outage still shows tides and a wind-only score. | The UI has more states to handle, and each one is unit tested. |
| **Injected clock everywhere** | `DateProviding` makes cache expiry, the "now" line, relative times and scoring deterministic. | Remembering to use `clock.now()` instead of `Date()` takes discipline. A screenshot pass caught exactly that bug. |
| **App Group cache** | The widget and Siri read the same cached responses the app fetched, so they don't make extra network calls. | Running on a real device needs a signing team with the App Group capability. The simulator and CI don't. |
| **Feature flags: bundled JSON plus local overrides** | `FeatureFlagSource` is a protocol, so remote config can be added later with no call-site changes. Overrides also work as launch arguments (`-flag.quakesTab NO`), which the UI tests use. | No remote config yet, by design for a sample app. |
| **A scoring formula you can explain** | Linear ramps with stated thresholds (waves ≤ 0.6 m is ideal, wind ≤ 10 km/h is ideal, tide is relative to the day's range), documented in `BeachWindowScorer`. | It reflects my own preferences, not a validated model. |
| **Hand-written Xcode project** | Xcode's folder-synced groups keep `project.pbxproj` small, so no XcodeGen or Tuist is needed. | New targets are added in Xcode, not from a spec file. |

**Accessibility:**
- Dynamic Type throughout. Cards and grids switch to one column at accessibility sizes, and magnitude badges use `@ScaledMetric`.
- VoiceOver labels on every custom control, plus an Audio Graph (`AXChartDescriptor`) for the tide chart.
- 44-point tap targets on custom controls (e.g. the favourite star).
- System colors, so dark mode works automatically.

**Concurrency:** the whole project builds in the Swift 6 language mode with strict concurrency and warnings treated as errors. The cache stores are actors, repositories are `Sendable` structs, and view models run on the main actor.

## Run it

Requires Xcode 26 or later. No setup, no API keys.

```bash
git clone https://github.com/Harkfosho/coastwatch.git
cd coastwatch
open Coastwatch.xcodeproj   # then Run on any iPhone simulator
```

To see the exact data in the screenshots (noon on 6 Dec 2026, recorded responses, no network), add `-ui-testing` under Edit Scheme › Run › Arguments.

## Run the tests

```bash
scripts/test.sh                # package tests, then app unit + UI tests, on "iPhone 17"
scripts/test.sh "iPhone 16"    # or any simulator you have
swift test --package-path CoastwatchKit   # just the core logic, on macOS, in seconds
```

| Suite | What it covers | Count |
| --- | --- | --- |
| `CoastwatchCoreTests` (Swift Testing) | Cache freshness and stale fallback, disk store, API parsing and request building for all three providers (including NOAA's "HTTP 200 with an error" responses), scoring, best window, DST, quake alert rules, flags | 40 |
| `CoastwatchTests` (Swift Testing) | All four view models, the alert checker, deep links. No network: every test uses protocol fakes and fixtures | 24 |
| `CoastwatchUITests` (XCTest) | Detail screen, favourites, distance sorting, quakes flow, flags hiding a tab and the score, Spanish UI | 7 |

CI runs the same script on a GitHub-hosted macOS runner for every push and pull request.

## What I'd do next

- **Snapshot tests** for each screen at the largest Dynamic Type size, in light and dark mode.
- **Remote feature flags** behind the existing `FeatureFlagSource` protocol, plus a kill switch for alerts.
- **Swell direction and tide-pool alerts:** for example, notify me when a negative low tide happens in daylight.
- **Widget interactivity:** switch beaches from the widget with an App Intent button.
- **A Live Activity** that counts down to the next low tide.
- **Translate the Siri phrases.** The app, widget and intent responses are in Spanish, but the spoken trigger phrases are English-only for now.

## Data and disclaimer

- Tides: [NOAA CO-OPS](https://tidesandcurrents.noaa.gov), US government, public domain.
- Marine and weather data: [Open-Meteo.com](https://open-meteo.com), licensed under CC BY 4.0.
- Earthquakes: [USGS Earthquake Hazards Program](https://earthquake.usgs.gov), US government, public domain.

Coastwatch is a portfolio sample. Its information is not for navigation, swimming safety or emergency decisions.

Released under the [MIT License](LICENSE).
