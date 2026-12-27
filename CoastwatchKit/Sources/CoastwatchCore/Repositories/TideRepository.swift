import Foundation

public protocol TideRepository: Sendable {
    /// Hourly heights and highs/lows for the Pacific day containing `day` and the seven after it.
    func tides(for station: TideStation, startingOn day: Date, policy: RefreshPolicy) async throws -> Cached<TideForecast>
    /// Highs and lows only, for `days` Pacific days from the one containing `day`.
    func extremes(for station: TideStation, startingOn day: Date, days: Int, policy: RefreshPolicy) async throws -> Cached<[TideExtreme]>
}

/// NOAA CO-OPS tide predictions. Predictions are astronomical and never change,
/// so a day's forecast is cached for 24 hours.
public struct NOAATideRepository: TideRepository {
    public static let maxAge: TimeInterval = 24 * 60 * 60
    static let baseURL = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"

    private let http: any HTTPClient
    private let loader: CachedLoader

    public init(http: any HTTPClient, loader: CachedLoader) {
        self.http = http
        self.loader = loader
    }

    public func tides(for station: TideStation, startingOn day: Date, policy: RefreshPolicy) async throws -> Cached<TideForecast> {
        let begin = PacificTime.dayStamp(day)
        let lastDay = PacificTime.calendar.date(byAdding: .day, value: PacificTime.forecastDays - 1, to: day) ?? day
        let end = PacificTime.dayStamp(lastDay)
        let http = self.http

        return try await loader.load(key: "tides.week.\(station.id).\(begin)", maxAge: Self.maxAge, policy: policy) {
            async let hourly = Self.fetchPredictions(http: http, station: station, begin: begin, end: end, interval: "h")
            async let extremes = Self.fetchPredictions(http: http, station: station, begin: begin, end: end, interval: "hilo")
            return try await Self.makeForecast(stationID: station.id, hourly: hourly, extremes: extremes)
        }
    }

    public func extremes(for station: TideStation, startingOn day: Date, days: Int, policy: RefreshPolicy) async throws -> Cached<[TideExtreme]> {
        let begin = PacificTime.dayStamp(day)
        let lastDay = PacificTime.calendar.date(byAdding: .day, value: days - 1, to: day) ?? day
        let end = PacificTime.dayStamp(lastDay)
        let http = self.http

        // No date in the key, so an earlier download still covers most of the range offline.
        return try await loader.load(key: "tides.extremes.\(days).\(station.id)", maxAge: Self.maxAge, policy: policy) {
            try await Self.makeExtremes(Self.fetchPredictions(http: http, station: station, begin: begin, end: end, interval: "hilo"))
        }
    }

    static func url(station: TideStation, begin: String, end: String, interval: String) throws -> URL {
        try URLComponents.url(baseURL, [
            "station": station.id,
            "product": "predictions",
            "datum": "MLLW",
            "units": "metric",
            "time_zone": "lst_ldt",
            "format": "json",
            "interval": interval,
            "begin_date": begin,
            "end_date": end,
            "application": "Coastwatch",
        ])
    }

    private static func fetchPredictions(
        http: any HTTPClient, station: TideStation, begin: String, end: String, interval: String
    ) async throws -> [NOAAResponse.Prediction] {
        let data = try await http.data(for: .get(url(station: station, begin: begin, end: end, interval: interval)))
        let response = try JSONDecoder().decode(NOAAResponse.self, from: data)
        if let error = response.error {
            throw HTTPError.api(message: error.message)
        }
        return response.predictions ?? []
    }

    static func makeForecast(
        stationID: String, hourly: [NOAAResponse.Prediction], extremes: [NOAAResponse.Prediction]
    ) throws -> TideForecast {
        let points = try hourly.map { prediction in
            TidePoint(time: try prediction.date(), heightMeters: try prediction.height())
        }
        return TideForecast(stationID: stationID, points: points, extremes: try makeExtremes(extremes))
    }

    static func makeExtremes(_ predictions: [NOAAResponse.Prediction]) throws -> [TideExtreme] {
        try predictions.map { prediction in
            TideExtreme(
                time: try prediction.date(),
                heightMeters: try prediction.height(),
                kind: prediction.type?.uppercased() == "H" ? .high : .low
            )
        }
    }
}

/// NOAA reports errors as HTTP 200 with an `error` object, and numbers as strings.
struct NOAAResponse: Decodable {
    struct Prediction: Decodable {
        let t: String
        let v: String
        let type: String?

        func date() throws -> Date {
            guard let date = PacificTime.parseLocalTimestamp(t) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Bad NOAA time \(t)"))
            }
            return date
        }

        func height() throws -> Double {
            guard let value = Double(v) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Bad NOAA height \(v)"))
            }
            return value
        }
    }

    struct APIError: Decodable { let message: String }

    let predictions: [Prediction]?
    let error: APIError?
}
