# Coastwatch

**San Diego beach conditions and nearby earthquakes, in one iOS app.**

Coastwatch pulls NOAA tides, Open-Meteo waves and weather, and USGS earthquakes into a daily beach score and the best time to go. It works offline, sends quake and low-tide alerts, and ships with widgets, a Live Activity countdown, and Siri shortcuts in English and Spanish.

[![CI](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![iOS 27+](https://img.shields.io/badge/iOS-27%2B-blue) ![No app dependencies](https://img.shields.io/badge/app%20dependencies-0-brightgreen) ![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)

| Beaches | Beach detail | Detail (dark) | Quakes | Quake map | Settings (dark) |
| --- | --- | --- | --- | --- | --- |
| ![Beaches](docs/screenshots/beaches-light.png) | ![Detail](docs/screenshots/detail-light.png) | ![Detail dark](docs/screenshots/detail-dark.png) | ![Quakes](docs/screenshots/quakes-light.png) | ![Map](docs/screenshots/map-light.png) | ![Settings dark](docs/screenshots/settings-dark.png) |

## Features

- **Beach score and best window.** Every daylight hour is scored from tide, waves and wind, for example "Best today: 9 AM–5 PM · Low tide · Light wind".
- **Swell.** Height, period and compass direction, with a fallback to overall wave height when swell is missing.
- **Interactive tide chart.** Scrub the curve, with night shading, a highlighted best window, labelled highs and lows, and a VoiceOver Audio Graph.
- **Earthquakes near San Diego.** List or map, filter by magnitude and time, open any quake for details.
- **Nearby-quake and low-tide alerts.** Notifications for quakes above your threshold, and for daylight lows below your chosen height at your beach.
- **Low-tide Live Activity.** Lock Screen and Dynamic Island countdown that ends itself after the low.
- **Widgets and Siri.** Home and Lock Screen tide widgets, a beach-switcher widget, and Shortcuts in English and Spanish.
- **Nearest beach, offline cache, accessibility.** Sort by distance, show last-known data when offline, and support Dynamic Type, VoiceOver and dark mode.

## Getting started

Requires Xcode 27 or later. The app runs on iOS 27 and later. There are no API keys or other setup steps.

```bash
git clone https://github.com/Harkfosho/coastwatch.git
cd coastwatch
open Coastwatch.xcodeproj
```

Then run the **Coastwatch** scheme on an iPhone simulator.

To run on a device, choose your team under Signing & Capabilities for the app and widget targets, and change the bundle identifiers and the App Group (`group.app.coastwatch`) to ones your team owns. The App Group is set in both `.entitlements` files in `Config/` and in `AppGroup.identifier`.

**Demo mode.** Launch with the `-ui-testing` argument (Edit Scheme › Run › Arguments) to use recorded API responses and a clock fixed at noon on 6 Dec 2026. This is the data shown in the screenshots, and it needs no network.

## Testing

`scripts/test.sh` runs the CoastwatchKit package tests plus the app's unit, snapshot and UI tests on an iPhone simulator. Snapshot references live in `SnapshotReferences/` and are pinned to iPhone 18 Pro Max. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the full suite table, recording notes and demo-mode details.

## Architecture

A local Swift package (`CoastwatchKit`) owns models, networking, caching, scoring and feature flags. The SwiftUI app, widget extension and App Intents compose on top of it through protocols and an `AppEnvironment` composition root. Caching is offline-first in an App Group so the widget and Siri reuse what the app already downloaded. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the diagram, folder map and design notes.

## Possible next steps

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
