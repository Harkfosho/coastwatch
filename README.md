# Coastwatch

**San Diego beach conditions and nearby earthquakes, in one iOS app.**

Coastwatch pulls NOAA tides, Open-Meteo waves and weather, and USGS earthquakes into a daily beach score and the best time to go. It works offline, sends quake and low-tide alerts, and ships with widgets, a Live Activity countdown, and Siri shortcuts in English and Spanish.

**[Download on the App Store](https://apps.apple.com/app/id6846633405)**

[![CI](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Harkfosho/coastwatch/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![iOS 27+](https://img.shields.io/badge/iOS-27%2B-blue) ![No app dependencies](https://img.shields.io/badge/app%20dependencies-0-brightgreen) ![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)

| Beaches | Beach detail | Detail (dark) | Quakes | Quake map | Settings (dark) |
| --- | --- | --- | --- | --- | --- |
| ![Beaches](docs/screenshots/beaches-light.png) | ![Detail](docs/screenshots/detail-light.png) | ![Detail dark](docs/screenshots/detail-dark.png) | ![Quakes](docs/screenshots/quakes-light.png) | ![Map](docs/screenshots/map-light.png) | ![Settings dark](docs/screenshots/settings-dark.png) |

## Features

- **Beach score and best window.** Every daylight hour is scored from tide, waves and wind, for example "Best today: 9 AM–5 PM · Low tide · Light wind".
- **Best beach today.** Ranks every beach for your activity and the daylight still left, with the reasons.
- **Next 7 days.** The best time each day for your activity, with waves, temperature, chance of rain, any alerts already issued and the best day marked.
- **Tide pool planner.** Daylight low tides for the next 90 days at each tide pool beach, with safety notes and a reminder the day before.
- **Plan sharing.** Send friends a beach and a time as a card with the forecast and any warnings. They don't need the app.
- **20 beaches, Oceanside to Imperial Beach.** Filter by dogs, restrooms, showers, lifeguards, wheelchair access or tide pools. The ranking follows the filters.
- **Five activities.** Score a beach for walking, swimming, surfing, tide pools or a family day. Surfers and swimmers want opposite waves, so each has its own ranges.
- **Safety first.** National Weather Service alerts and rip current risk appear on the beach screen and limit the score, so a dangerous hour is never the "best window" for swimming.
- **Swell.** Height, period and compass direction, with a fallback to overall wave height when swell is missing.
- **Interactive tide chart.** Scrub the curve, with night shading, a highlighted best window, labelled highs and lows, and a VoiceOver Audio Graph.
- **Earthquakes near San Diego.** List or map, filter by magnitude and time, open any quake for details.
- **Nearby-quake and low-tide alerts.** Notifications for quakes above your threshold, and for daylight lows below your chosen height at your beach.
- **Low-tide Live Activity.** Lock Screen and Dynamic Island countdown that ends itself after the low.
- **Widgets and Siri.** Home and Lock Screen tide widgets, a beach-switcher widget, and Shortcuts in English and Spanish.
- **Nearest beach, offline cache, accessibility.** Sort by distance, show last-known data when offline, and support Dynamic Type, VoiceOver and dark mode.

## Architecture

A local Swift package (`CoastwatchKit`) owns models, networking, caching, scoring and feature flags. The SwiftUI app, widget extension and App Intents compose on top of it through protocols and an `AppEnvironment` composition root. Caching is offline-first in an App Group so the widget and Siri reuse what the app already downloaded. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the diagram, folder map and design notes. Setup, testing and demo mode live in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Possible next steps

- Show the swell on the widgets and the Live Activity.
- Snapshot tests for the widgets and the Live Activity.

## Data sources

- Beach amenities: [California Coastal Commission](https://www.coastal.ca.gov/access/) public access data; dog rules from each city or state park.
- Tides: [NOAA CO-OPS](https://tidesandcurrents.noaa.gov), public domain.
- Marine and weather forecasts: [Open-Meteo.com](https://open-meteo.com), licensed under CC BY 4.0.
- Alerts and rip current risk: [National Weather Service](https://www.weather.gov/sgx/), public domain.
- Earthquakes: [USGS Earthquake Hazards Program](https://earthquake.usgs.gov), public domain.

## Disclaimer

Coastwatch's information is not for navigation, swimming safety or emergency decisions. Always check official sources and lifeguard guidance.

## License

[MIT](LICENSE)
