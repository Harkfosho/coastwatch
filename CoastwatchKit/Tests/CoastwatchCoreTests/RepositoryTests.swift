import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("Repositories")
struct RepositoryTests {
    let clock = MutableClock(Fixtures.referenceDate)

    private func loader(_ store: InMemoryCacheStore = InMemoryCacheStore()) -> CachedLoader {
        CachedLoader(store: store, clock: clock)
    }

    @Test("NOAA: requests hourly and hi/lo predictions for today and the next seven days, in metric")
    func noaaRequests() async throws {
        let http = StubHTTPClient { request in
            let interval = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "interval" }?.value
            return try Fixtures.data(named: interval == "hilo" ? "noaa-hilo" : "noaa-hourly")
        }
        let repository = NOAATideRepository(http: http, loader: loader())

        let result = try await repository.tides(for: .laJolla, startingOn: clock.now(), policy: .returnCacheElseLoad)

        #expect(http.requestCount == 2)
        let queries = http.requestedURLs.map { URLComponents(url: $0, resolvingAgainstBaseURL: false)!.queryItems! }
        for items in queries {
            let dict = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
            #expect(dict["station"] == "9410230")
            #expect(dict["begin_date"] == "20261206")
            #expect(dict["end_date"] == "20261213")
            #expect(dict["units"] == "metric")
            #expect(dict["time_zone"] == "lst_ldt")
        }
        #expect(Set(queries.compactMap { $0.first { $0.name == "interval" }?.value }) == ["h", "hilo"])

        let forecast = result.value
        #expect(forecast.points.count == 192)
        #expect(forecast.points.first?.time == pacific("2026-12-06 00:00"))
        #expect(forecast.extremes.first == TideExtreme(time: pacific("2026-12-06 00:21"), heightMeters: 0.613, kind: .low))
        #expect(forecast.extremes.contains { $0.kind == .high })
    }

    @Test("NOAA: an error body with HTTP 200 becomes an API error")
    func noaaErrorBody() async {
        let http = StubHTTPClient { _ in Data(#"{"error": {"message":"No Predictions data was found."}}"#.utf8) }
        let repository = NOAATideRepository(http: http, loader: loader())
        await #expect(throws: HTTPError.api(message: "No Predictions data was found.")) {
            _ = try await repository.tides(for: .laJolla, startingOn: clock.now(), policy: .returnCacheElseLoad)
        }
    }

    @Test("NOAA: a second call within 24 hours is served from cache")
    func noaaCaches() async throws {
        let http = StubHTTPClient { request in
            let isHiLo = request.url!.absoluteString.contains("interval=hilo")
            return try Fixtures.data(named: isHiLo ? "noaa-hilo" : "noaa-hourly")
        }
        let repository = NOAATideRepository(http: http, loader: loader())
        _ = try await repository.tides(for: .laJolla, startingOn: clock.now(), policy: .returnCacheElseLoad)
        clock.advance(by: 23 * 3_600)
        let second = try await repository.tides(for: .laJolla, startingOn: pacific("2026-12-06 08:00"), policy: .returnCacheElseLoad)
        #expect(second.origin == .cache)
        #expect(http.requestCount == 2)
    }

    @Test("Open-Meteo marine: decodes hourly waves and water temperature")
    func marineDecodes() async throws {
        let http = StubHTTPClient { _ in try Fixtures.data(named: "open-meteo-marine") }
        let repository = OpenMeteoMarineRepository(http: http, loader: loader())

        let forecast = try await repository.marine(at: BeachCatalog.defaultBeach.coordinate, day: clock.now(), policy: .returnCacheElseLoad).value

        #expect(forecast.hours.count == 192)
        let first = try #require(forecast.hours.first)
        #expect(first.time == pacific("2026-12-06 00:00"))
        #expect(first.waveHeightMeters == 1.28)
        #expect(first.swellHeightMeters == 0.88)
        #expect(first.swellPeriodSeconds == 8.95)
        #expect(first.swellDirectionDegrees == 270)
        #expect(forecast.hour(containing: pacific("2026-12-06 00:45"))?.time == first.time)

        let query = URLComponents(url: http.requestedURLs[0], resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "timezone", value: "America/Los_Angeles")))
        #expect(query.contains(URLQueryItem(name: "forecast_days", value: "8")))
    }

    @Test("Open-Meteo marine: a response without swell arrays still decodes")
    func marineDecodesWithoutSwell() async throws {
        let json = #"""
        {"hourly":{"time":["2026-12-06T00:00"],"wave_height":[1.1],"wave_period":[9.0],"wave_direction":[265],"sea_surface_temperature":[16.2]}}
        """#
        let http = StubHTTPClient { _ in Data(json.utf8) }
        let repository = OpenMeteoMarineRepository(http: http, loader: loader())
        let forecast = try await repository.marine(at: BeachCatalog.defaultBeach.coordinate, day: clock.now(), policy: .returnCacheElseLoad).value
        let hour = try #require(forecast.hours.first)
        #expect(hour.waveDirectionDegrees == 265)
        #expect(hour.swellHeightMeters == nil)
        #expect(hour.swellDirectionDegrees == nil)
    }

    @Test("A MarineForecast cached before swell existed still decodes")
    func legacyCachedMarineDecodes() throws {
        // The shape JSONEncoder wrote for MarineHour before the swell fields were added.
        let legacy = #"""
        {"hours":[{"time":786700800,"waveHeightMeters":1.2,"wavePeriodSeconds":10,"waveDirectionDegrees":270,"waterTemperatureCelsius":16}]}
        """#
        let forecast = try JSONDecoder().decode(MarineForecast.self, from: Data(legacy.utf8))
        let hour = try #require(forecast.hours.first)
        #expect(hour.waveHeightMeters == 1.2)
        #expect(hour.swellHeightMeters == nil)
        #expect(hour.swellPeriodSeconds == nil)
        #expect(hour.swellDirectionDegrees == nil)
    }

    @Test("Open-Meteo weather: decodes wind, temperature, sunrise and sunset")
    func weatherDecodes() async throws {
        let http = StubHTTPClient { _ in try Fixtures.data(named: "open-meteo-forecast") }
        let repository = OpenMeteoWeatherRepository(http: http, loader: loader())

        let forecast = try await repository.weather(at: BeachCatalog.defaultBeach.coordinate, day: clock.now(), policy: .returnCacheElseLoad).value

        #expect(forecast.hours.count == 192)
        let sun = try #require(forecast.sunTimes(onDayContaining: clock.now()))
        #expect(sun.sunrise == pacific("2026-12-06 06:37"))
        #expect(sun.sunset == pacific("2026-12-06 16:42"))
        #expect(forecast.hours.allSatisfy { $0.windSpeedKph != nil })
        #expect(forecast.hours.allSatisfy { $0.rainChancePercent != nil })
        #expect(forecast.sunTimes.count == 8)
    }

    @Test("USGS: decodes GeoJSON newest first and builds the regional query")
    func usgsDecodes() async throws {
        let http = StubHTTPClient { _ in try Fixtures.data(named: "usgs-quakes") }
        let repository = USGSQuakeRepository(http: http, loader: loader())

        let quakes = try await repository.quakes(matching: .sanDiegoRegion, policy: .returnCacheElseLoad).value

        #expect(quakes.count == 41)
        #expect(quakes == quakes.sorted { $0.time > $1.time })
        #expect(quakes.allSatisfy { $0.magnitude >= 2 })
        #expect(quakes.allSatisfy { $0.coordinate.distanceKilometers(to: .sanDiego) <= 301 })
        #expect(quakes.map(\.magnitude).max() == 4.01)

        let query = Dictionary(uniqueKeysWithValues: URLComponents(url: http.requestedURLs[0], resolvingAgainstBaseURL: false)!
            .queryItems!.map { ($0.name, $0.value ?? "") })
        #expect(query["maxradiuskm"] == "300")
        #expect(query["minmagnitude"] == "2.0")
        #expect(query["format"] == "geojson")
        #expect(query["starttime"]?.hasPrefix("2026-11-29") == true)
    }

    @Test("USGS: events without a magnitude are skipped")
    func usgsSkipsMissingMagnitude() async throws {
        let json = #"""
        {"features":[
          {"id":"a","properties":{"mag":null,"place":"x","time":1796587200000,"url":null},"geometry":{"coordinates":[-117,32,5]}},
          {"id":"b","properties":{"mag":2.5,"place":"y","time":1796587200000,"url":"https://example.com"},"geometry":{"coordinates":[-117,32,5]}}
        ]}
        """#
        let http = StubHTTPClient { _ in Data(json.utf8) }
        let quakes = try await USGSQuakeRepository(http: http, loader: loader())
            .quakes(matching: .sanDiegoRegion, policy: .returnCacheElseLoad).value
        #expect(quakes.map(\.id) == ["b"])
        #expect(quakes[0].depthKilometers == 5)
    }
}
