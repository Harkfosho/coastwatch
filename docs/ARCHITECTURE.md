# Architecture

```mermaid
flowchart TB
    subgraph App["Coastwatch app (SwiftUI, @Observable, MainActor)"]
        Views["Views<br/>Beaches · Detail · Quakes · Settings"]
        VMs["View models<br/>BeachList · BeachDetail · Quakes · Settings"]
        Env["AppEnvironment<br/>(composition root: live / UI-test / preview)"]
        Intents["App Intents + Shortcuts<br/>(English, Spanish)"]
        Alerts["AlertRefresh<br/>quake + low-tide checkers<br/>tide pool reminders<br/>(BGAppRefresh + notifications)"]
        Live["LiveActivityController<br/>(ActivityKit)"]
    end
    Widget["Widget extension<br/>tide widget · beach switcher<br/>low-tide Live Activity"]

    subgraph Kit["CoastwatchKit (local Swift package, no UI)"]
        Forecast["BeachForecastService<br/>+ BeachWindowScorer"]
        Repos["Repositories (protocols)<br/>Tide · Marine · Weather · Quake · Safety"]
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
    HTTP --> NWS[(Weather Service)]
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
- **Repositories.** Each data source is a protocol (`TideRepository`, `MarineRepository`, `WeatherRepository`, `QuakeRepository`, `SafetyRepository`) with a NOAA, Open-Meteo, USGS or National Weather Service implementation. They all make requests through a single `HTTPClient` protocol, which tests and demo mode replace with recorded responses.
- **Offline-first caching.** `CachedLoader` decides how long each response stays fresh: 24 hours for tide predictions, 1 hour for marine, weather and surf zone forecasts, and 10 minutes for earthquakes and weather alerts. When a request fails, it returns the last saved response and marks it as out of date. Responses are stored in the App Group container, so the widget and Siri reuse what the app has already downloaded.
- **Independent data sources.** A beach report keeps a separate result for each source. If the marine forecast is unavailable, the app still shows tides and a score based on wind alone.
- **Beach score.** `BeachWindowScorer` scores each hour for one `BeachActivity`. Walking is the default and the original score: it weights waves at 40%, wind at 30% and tide at 30%. Waves of 0.6 m or less and wind of 10 km/h or less score best, and tide is scored relative to the day's range. The best window is the run of consecutive daylight hours scoring 60 or more with the highest average score. The other activities have their own inputs and ranges, and are not scored at all without their essential input (waves, or tide for tide pools). Changing activity rescores the loaded report without a request.
- **Safety limits.** `SafetyOutlook` caps an hour's score when an alert overlaps it or the day's rip current risk is raised, depending on the activity. For example, high rip current risk caps swimming at 30, below the 60 a best window needs. Watches are shown but don't cap anything, except for tsunamis. The app never treats missing data as safe: a failed or out-of-date alert check is stated on screen, and a day the surf forecast doesn't cover shows as unavailable.
- **Best today.** `BeachRanking` compares the best window still ahead at every beach. Loading all beaches at once would repeat requests for shared tide stations and the surf forecast, so `CachedLoader` lets simultaneous loads of one key share a fetch.
- **Next 7 days.** Every forecast request covers eight days, so `BeachReport.weekOutlook()` scores the seven after today without another request. Alerts limit the days they overlap. The surf zone forecast only reaches a day or two ahead, so later days have no rip current risk rather than a low one, and the card says so. The best day is never one with a safety limit or a 50% or higher chance of rain. For water activities it also can't be one of the three days after likely rain, because San Diego County advises staying out of the water for 72 hours after rain. Rain that fell before today isn't known, and rain doesn't change the score itself.
- **Beaches with a poor water record.** There is no live water quality feed yet. In 2025 Imperial Beach, Silver Strand and Coronado were closed, mostly for sewage, on about 340, 185 and 108 days, and La Jolla Cove was under a bacteria advisory on 148 (state Beach Watch records). `Beach.hasPoorWaterHistory` caps their in-water scores just below "good", so they are never recommended for the water.
- **Weather alerts need two lookups.** NWS puts many shoreline points in the ocean's forecast zone, so asking by point alone misses advisories for the coast. The app asks for the coastal zone (`CAZ043`) and for the beach's point, and merges them. If either fails, the check counts as failed.
- **Amenities.** `BeachAmenities` is compiled into the catalog from the Coastal Commission's December 2026 access data. Dog rules come from the city or state park that runs the beach, and are nil where no official rule could be confirmed. `Beach.suits(_:)` keeps beaches out of rankings they don't belong in, such as tide pools at a beach without any.
- **Rip current risk is parsed from text.** NWS publishes the Surf Zone Forecast only as a text bulletin, so `SurfZoneTextParser` reads the San Diego County section. If the format changes, parsing fails with an error and the risk shows as unavailable.
- **Tide pool planner.** Lists daylight lows at or below 0 m for the next 90 days, at the three beaches with tide pools. NOAA returns the whole range of highs and lows in one request, cached without a date in its key so an earlier copy still works offline. The weather forecast only has eight days of sun times, so `SolarCalculator` works out sunrise and sunset. Days within the forecast show the tide pool score, waves and alerts for the hour of the low. Later days say that conditions aren't known, and a day without wave data gets no score.
- **Tide pool reminders.** `TidePoolReminders` schedules a local notification 24 hours before a low, so iOS delivers it without a background refresh. The saved list is the source of truth: when `alertsKillSwitch` or the flag turns reminders off, `sync()` cancels what is scheduled, and restores it afterwards. That happens when the app opens or refreshes in the background, so a pause can't reach a reminder that is due before then. The low-tide alert skips lows that have a reminder.
- **Plan sharing.** A `BeachPlan` is one beach and time with its forecast: the best window left on a day, or a low from the planner. `BeachPlanImage` draws it as a PNG on the device with `ImageRenderer`, and the same facts go along as text with an App Store link, so friends don't need the app. A sent card never updates, so it carries its warnings, says what isn't known and shows when the forecast was downloaded.
- **Feature flags, local and remote.** Defaults ship in `FeatureFlags.json`. The app also downloads `Config/flags.json` from this repository's `main` branch through the same cached loader (at most once an hour), and its values win over the bundled ones; when it can't be fetched or decoded, the last good copy or the bundled defaults are used. Launch arguments such as `-flag.quakesTab NO` override both. Debug Settings also exposes per-flag overrides for local experimentation. The remote file can also set `alertsKillSwitch`, which pauses every alert even if a local override turns alerts on, and Settings then says that alerts are paused. The widget and Siri read the same saved snapshot through the App Group.
- **Alerts.** One background refresh task (`AlertRefresh`) fetches the remote flags and then runs the quake and low-tide checks, so `BGTaskSchedulerPermittedIdentifiers` lists a single task. The low-tide check uses NOAA's predicted lows and the day's sunrise and sunset, looks 24 hours ahead, and remembers which lows it has already announced.
- **Live Activity.** `ActivityKit` sits behind a `LiveActivityControlling` protocol so the beach detail view model can be tested with a fake. The countdown uses `Text(timerInterval:)`, so it keeps ticking without updates from the app.
- **Testable time.** Every date comes from an injected `DateProviding` clock, so cache expiry, scoring and relative times are deterministic in tests.
- **Concurrency.** The project builds in the Swift 6 language mode with strict concurrency checking and warnings treated as errors. The cache stores are actors and the repositories are `Sendable` structs.
- **No third-party code in the app.** The app and widget use only Apple frameworks: SwiftUI, Swift Charts, MapKit, WidgetKit, ActivityKit, App Intents, Core Location, BackgroundTasks and UserNotifications. The test target alone uses [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing).
