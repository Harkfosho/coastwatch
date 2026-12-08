import Foundation

/// Everything known about one hour at one beach.
public struct HourlyConditions: Hashable, Sendable {
    public let time: Date
    public let tideHeightMeters: Double?
    public let waveHeightMeters: Double?
    public let wavePeriodSeconds: Double?
    public let windSpeedKph: Double?
    public let airTemperatureCelsius: Double?
    public let waterTemperatureCelsius: Double?
    public let isDaylight: Bool
    /// Where the waves come from, in degrees clockwise from north.
    public let waveDirectionDegrees: Double?
    public let swellHeightMeters: Double?
    public let swellPeriodSeconds: Double?
    public let swellDirectionDegrees: Double?

    public init(time: Date, tideHeightMeters: Double?, waveHeightMeters: Double?, wavePeriodSeconds: Double?,
                windSpeedKph: Double?, airTemperatureCelsius: Double?, waterTemperatureCelsius: Double?, isDaylight: Bool,
                waveDirectionDegrees: Double? = nil, swellHeightMeters: Double? = nil,
                swellPeriodSeconds: Double? = nil, swellDirectionDegrees: Double? = nil) {
        self.time = time
        self.tideHeightMeters = tideHeightMeters
        self.waveHeightMeters = waveHeightMeters
        self.wavePeriodSeconds = wavePeriodSeconds
        self.windSpeedKph = windSpeedKph
        self.airTemperatureCelsius = airTemperatureCelsius
        self.waterTemperatureCelsius = waterTemperatureCelsius
        self.isDaylight = isDaylight
        self.waveDirectionDegrees = waveDirectionDegrees
        self.swellHeightMeters = swellHeightMeters
        self.swellPeriodSeconds = swellPeriodSeconds
        self.swellDirectionDegrees = swellDirectionDegrees
    }
}

/// Why an hour scored the way it did. The UI turns these into short phrases.
public enum ScoreFactor: String, CaseIterable, Hashable, Sendable {
    case lowTide, calmWaves, lightWind
    case highTide, bigWaves, strongWind
    case dark

    public var isPositive: Bool {
        switch self {
        case .lowTide, .calmWaves, .lightWind: true
        case .highTide, .bigWaves, .strongWind, .dark: false
        }
    }
}

public struct HourScore: Hashable, Sendable {
    public let time: Date
    /// 0–100. Higher means a better hour for a walk or a swim.
    public let value: Int
    public let factors: Set<ScoreFactor>

    public init(time: Date, value: Int, factors: Set<ScoreFactor>) {
        self.time = time
        self.value = value
        self.factors = factors
    }
}

/// The best stretch of consecutive good hours.
public struct BeachWindow: Hashable, Sendable {
    public let start: Date
    /// Exclusive: the end of the last good hour.
    public let end: Date
    public let averageScore: Int
    public let peakScore: Int
    /// Positive factors that hold for most of the window, in a stable order.
    public let highlights: [ScoreFactor]

    public init(start: Date, end: Date, averageScore: Int, peakScore: Int, highlights: [ScoreFactor]) {
        self.start = start
        self.end = end
        self.averageScore = averageScore
        self.peakScore = peakScore
        self.highlights = highlights
    }
}

/// Rates each hour of a beach day from tide, waves, wind and daylight.
///
/// - Waves: 1.0 at or below 0.6 m, falling to 0 at 2 m.
/// - Wind: 1.0 at or below 10 km/h, falling to 0 at 35 km/h.
/// - Tide: relative to the day's range, so the day's lowest tide (most sand) scores 1.0.
/// - Night hours score 0.
/// Missing inputs are left out and the remaining weights are renormalised.
public struct BeachWindowScorer: Sendable {
    public struct Weights: Sendable {
        public var tide: Double
        public var waves: Double
        public var wind: Double

        public init(tide: Double, waves: Double, wind: Double) {
            self.tide = tide
            self.waves = waves
            self.wind = wind
        }
    }

    public let weights: Weights
    /// Hours at or above this score can start or extend a window.
    public let goodScore: Int

    public init(weights: Weights = Weights(tide: 0.3, waves: 0.4, wind: 0.3), goodScore: Int = 60) {
        self.weights = weights
        self.goodScore = goodScore
    }

    public func score(_ hours: [HourlyConditions]) -> [HourScore] {
        let tides = hours.compactMap(\.tideHeightMeters)
        let tideRange = (tides.min() ?? 0, tides.max() ?? 0)

        return hours.compactMap { hour in
            guard hour.isDaylight else {
                return HourScore(time: hour.time, value: 0, factors: [.dark])
            }
            var parts: [(weight: Double, value: Double)] = []
            var factors: Set<ScoreFactor> = []

            if let waves = hour.waveHeightMeters {
                let value = Self.descending(waves, best: 0.6, worst: 2.0)
                parts.append((weights.waves, value))
                if waves <= 0.8 { factors.insert(.calmWaves) }
                if waves >= 1.5 { factors.insert(.bigWaves) }
            }
            if let wind = hour.windSpeedKph {
                let value = Self.descending(wind, best: 10, worst: 35)
                parts.append((weights.wind, value))
                if wind <= 12 { factors.insert(.lightWind) }
                if wind >= 25 { factors.insert(.strongWind) }
            }
            if let tide = hour.tideHeightMeters {
                let span = tideRange.1 - tideRange.0
                let value = span < 0.01 ? 0.5 : 1 - (tide - tideRange.0) / span
                parts.append((weights.tide, value))
                if value >= 0.75 { factors.insert(.lowTide) }
                if value <= 0.25 { factors.insert(.highTide) }
            }

            let totalWeight = parts.reduce(0) { $0 + $1.weight }
            // Tide alone says little about conditions; require waves or wind.
            guard hour.waveHeightMeters != nil || hour.windSpeedKph != nil, totalWeight > 0 else { return nil }
            let weighted = parts.reduce(0) { $0 + $1.weight * $1.value } / totalWeight
            return HourScore(time: hour.time, value: Int((weighted * 100).rounded()), factors: factors)
        }
    }

    /// The best run of consecutive hours scoring at least `goodScore`, ending after `notBefore`.
    /// Ranked by average score, then length, then earliest start.
    public func bestWindow(in scores: [HourScore], notBefore: Date? = nil) -> BeachWindow? {
        let sorted = scores.sorted { $0.time < $1.time }
        var runs: [[HourScore]] = []
        var current: [HourScore] = []

        for score in sorted {
            let isGood = score.value >= goodScore && !score.factors.contains(.dark)
            let continues = current.last.map { score.time.timeIntervalSince($0.time) <= 3_600 } ?? true
            if isGood && continues {
                current.append(score)
            } else {
                if !current.isEmpty { runs.append(current) }
                current = isGood ? [score] : []
            }
        }
        if !current.isEmpty { runs.append(current) }

        if let notBefore {
            runs = runs.filter { ($0.last!.time.addingTimeInterval(3_600)) > notBefore }
        }

        func average(_ run: [HourScore]) -> Double {
            Double(run.reduce(0) { $0 + $1.value }) / Double(run.count)
        }

        let best = runs.max { lhs, rhs in
            let (a, b) = (average(lhs), average(rhs))
            if a != b { return a < b }
            if lhs.count != rhs.count { return lhs.count < rhs.count }
            return lhs[0].time > rhs[0].time
        }
        guard let best, let first = best.first, let last = best.last else { return nil }

        let highlights = ScoreFactor.allCases.filter { factor in
            factor.isPositive && best.filter { $0.factors.contains(factor) }.count * 2 >= best.count
        }
        return BeachWindow(
            start: first.time,
            end: last.time.addingTimeInterval(3_600),
            averageScore: Int(average(best).rounded()),
            peakScore: best.map(\.value).max() ?? 0,
            highlights: highlights
        )
    }

    /// 1 at or below `best`, 0 at or above `worst`, linear between.
    static func descending(_ value: Double, best: Double, worst: Double) -> Double {
        min(1, max(0, (worst - value) / (worst - best)))
    }
}
