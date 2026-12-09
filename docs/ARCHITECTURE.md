# Architecture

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

## How it works

- **MVVM.** View models are `@MainActor @Observable` classes that get their dependencies through their initializers. `AppEnvironment` builds the dependencies once, for the live app, UI tests or SwiftUI previews.
- **Repositories.** Each data source is a protocol (`TideRepository`, `MarineRepository`, `WeatherRepository`, `QuakeRepository`) with a NOAA, Open-Meteo or USGS implementation. They all make requests through a single `HTTPClient` protocol, which tests and demo mode replace with recorded responses.
- **Offline-first caching.** `CachedLoader` decides how long each response stays fresh: 24 hours for tide predictions, 1 hour for marine and weather forecasts, and 10 minutes for earthquakes. When a request fails, it returns the last saved response and marks it as out of date. Responses are stored in the App Group container, so the widget and Siri reuse what the app has already downloaded.
- **Independent data sources.** A beach report keeps a separate result for each source. If the marine forecast is unavailable, the app still shows tides and a score based on wind alone.
- **Beach score.** `BeachWindowScorer` weights waves at 40%, wind at 30% and tide at 30%. Waves of 0.6 m or less and wind of 10 km/h or less score best, and tide is scored relative to the day's range. The best window is the run of consecutive daylight hours scoring 60 or more with the highest average score.
- **Feature flags, local and remote.** Defaults ship in `FeatureFlags.json`. The app also downloads `Config/flags.json` from this repository's `main` branch through the same cached loader (at most once an hour), and its values win over the bundled ones; when it can't be fetched or decoded, the last good copy or the bundled defaults are used. Launch arguments such as `-flag.quakesTab NO` override both. Debug Settings also exposes per-flag overrides for local experimentation. The remote file can also set `alertsKillSwitch`, which pauses every alert even if a local override turns alerts on, and Settings then says that alerts are paused. The widget and Siri read the same saved snapshot through the App Group.
- **Alerts.** One background refresh task (`AlertRefresh`) fetches the remote flags and then runs the quake and low-tide checks, so `BGTaskSchedulerPermittedIdentifiers` lists a single task. The low-tide check uses NOAA's predicted lows and the day's sunrise and sunset, looks 24 hours ahead, and remembers which lows it has already announced.
- **Live Activity.** `ActivityKit` sits behind a `LiveActivityControlling` protocol so the beach detail view model can be tested with a fake. The countdown uses `Text(timerInterval:)`, so it keeps ticking without updates from the app.
- **Testable time.** Every date comes from an injected `DateProviding` clock, so cache expiry, scoring and relative times are deterministic in tests.
- **Concurrency.** The project builds in the Swift 6 language mode with strict concurrency checking and warnings treated as errors. The cache stores are actors and the repositories are `Sendable` structs.
- **No third-party code in the app.** The app and widget use only Apple frameworks: SwiftUI, Swift Charts, MapKit, WidgetKit, ActivityKit, App Intents, Core Location, BackgroundTasks and UserNotifications. The test target alone uses [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing).
