import Foundation

/// The composition root for data access, shared by the app, the widget and App Intents.
/// Everything is a protocol, so tests and UI-test runs build the same graph with fakes.
public struct CoastwatchServices: Sendable {
    public let clock: any DateProviding
    public let cache: any CacheStore
    public let tides: any TideRepository
    public let marine: any MarineRepository
    public let weather: any WeatherRepository
    public let quakes: any QuakeRepository
    public let safety: any SafetyRepository
    public let forecast: BeachForecastService

    public init(http: any HTTPClient, cache: any CacheStore, clock: any DateProviding) {
        let loader = CachedLoader(store: cache, clock: clock)
        self.clock = clock
        self.cache = cache
        self.tides = NOAATideRepository(http: http, loader: loader)
        self.marine = OpenMeteoMarineRepository(http: http, loader: loader)
        self.weather = OpenMeteoWeatherRepository(http: http, loader: loader)
        self.quakes = USGSQuakeRepository(http: http, loader: loader)
        self.safety = NWSSafetyRepository(http: http, loader: loader)
        self.forecast = BeachForecastService(tides: tides, marine: marine, weather: weather, safety: safety, clock: clock)
    }

    /// Real network, disk cache in the App Group container, real clock.
    public static func live() -> CoastwatchServices {
        CoastwatchServices(
            http: URLSessionHTTPClient(),
            cache: DiskCacheStore(directory: AppGroup.cacheDirectory),
            clock: SystemDateProvider()
        )
    }
}
