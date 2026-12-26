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
    public let uvIndex: Double?
    /// Shown, but not scored.
    public let rainChancePercent: Double?

    public init(time: Date, tideHeightMeters: Double?, waveHeightMeters: Double?, wavePeriodSeconds: Double?,
                windSpeedKph: Double?, airTemperatureCelsius: Double?, waterTemperatureCelsius: Double?, isDaylight: Bool,
                waveDirectionDegrees: Double? = nil, swellHeightMeters: Double? = nil,
                swellPeriodSeconds: Double? = nil, swellDirectionDegrees: Double? = nil,
                uvIndex: Double? = nil, rainChancePercent: Double? = nil) {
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
        self.uvIndex = uvIndex
        self.rainChancePercent = rainChancePercent
    }
}

/// Why an hour scored the way it did. The UI turns these into short phrases.
public enum ScoreFactor: String, CaseIterable, Hashable, Sendable {
    case lowTide, calmWaves, lightWind
    case highTide, bigWaves, strongWind
    case dark
    case goodSurf, longPeriod, warmWater
    case smallSurf, coldWater, highUV
    /// An alert, rip current risk or frequent closures hold the score below "good".
    case safetyAlert

    public var isPositive: Bool {
        switch self {
        case .lowTide, .calmWaves, .lightWind, .goodSurf, .longPeriod, .warmWater: true
        case .highTide, .bigWaves, .strongWind, .dark, .smallSurf, .coldWater, .highUV, .safetyAlert: false
        }
    }
}

public struct HourScore: Hashable, Sendable {
    public let time: Date
    /// 0–100. Higher means a better hour for the scored activity.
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

/// Rates each hour of a beach day for one activity.
///
/// Walking is the original score:
/// - Waves: 1.0 at or below 0.6 m, falling to 0 at 2 m.
/// - Wind: 1.0 at or below 10 km/h, falling to 0 at 35 km/h.
/// - Tide: relative to the day's range, so the day's lowest tide (most sand) scores 1.0.
/// - Night hours score 0.
/// Missing inputs are left out and the remaining weights are renormalised.
///
/// The other activities use their own inputs and ranges, listed in `inputs(for:tideRange:)`.
/// Each has one input it can't do without: waves for swimming, surfing and families, and tide
/// for tide pools. Without it the hour isn't scored, rather than scored on wind alone.
///
/// Safety information then limits the result; see `SafetyOutlook.scoreLimit`.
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

    public let activity: BeachActivity
    /// Used for walking only.
    public let weights: Weights
    /// Hours at or above this score can start or extend a window.
    public let goodScore: Int

    public init(activity: BeachActivity = .walk, weights: Weights = Weights(tide: 0.3, waves: 0.4, wind: 0.3), goodScore: Int = 60) {
        self.activity = activity
        self.weights = weights
        self.goodScore = goodScore
    }

    /// One thing that affects a score: how much it counts, and how good it is from 0 to 1.
    private struct Input {
        let weight: Double
        let value: Double
    }

    public func score(_ hours: [HourlyConditions], safety: SafetyOutlook = SafetyOutlook()) -> [HourScore] {
        let tides = hours.compactMap(\.tideHeightMeters)
        let tideRange = (low: tides.min() ?? 0, high: tides.max() ?? 0)

        return hours.compactMap { hour in
            guard hour.isDaylight else {
                return HourScore(time: hour.time, value: 0, factors: [.dark])
            }
            guard let inputs = inputs(for: hour, tideRange: tideRange) else { return nil }
            let totalWeight = inputs.reduce(0) { $0 + $1.weight }
            guard totalWeight > 0 else { return nil }
            let weighted = inputs.reduce(0) { $0 + $1.weight * $1.value } / totalWeight

            var factors = factors(for: hour, tideRange: tideRange)
            let limit = safety.scoreLimit(forHourStarting: hour.time, activity: activity)
            if limit < goodScore { factors.insert(.safetyAlert) }
            return HourScore(time: hour.time, value: min(limit, Int((weighted * 100).rounded())), factors: factors)
        }
    }

    /// Nil when the activity's essential input is missing.
    private func inputs(for hour: HourlyConditions, tideRange: (low: Double, high: Double)) -> [Input]? {
        func input(_ weight: Double, _ reading: Double?, _ rate: (Double) -> Double) -> Input? {
            reading.map { Input(weight: weight, value: rate($0)) }
        }
        let waves = hour.waveHeightMeters
        let wind = hour.windSpeedKph
        let relativeTide = hour.tideHeightMeters.map { Self.relativeLowness($0, in: tideRange) }

        switch activity {
        case .walk:
            // Tide alone says little about conditions; require waves or wind.
            guard waves != nil || wind != nil else { return nil }
            return [
                input(weights.waves, waves) { Self.descending($0, best: 0.6, worst: 2.0) },
                input(weights.wind, wind) { Self.descending($0, best: 10, worst: 35) },
                input(weights.tide, relativeTide) { $0 },
            ].compactMap(\.self)
        case .swim:
            guard waves != nil else { return nil }
            return [
                input(0.5, waves) { Self.descending($0, best: 0.6, worst: 1.6) },
                input(0.25, wind) { Self.descending($0, best: 10, worst: 30) },
                input(0.25, hour.waterTemperatureCelsius) { Self.ascending($0, worst: 13, best: 20) },
            ].compactMap(\.self)
        case .surf:
            guard waves != nil else { return nil }
            return [
                // Rideable from about waist high, best around head high, too big for most above 3 m.
                input(0.5, waves) { min(Self.ascending($0, worst: 0.4, best: 1.0), Self.descending($0, best: 2.0, worst: 3.5)) },
                input(0.25, hour.swellPeriodSeconds ?? hour.wavePeriodSeconds) { Self.ascending($0, worst: 6, best: 13) },
                input(0.25, wind) { Self.descending($0, best: 8, worst: 30) },
            ].compactMap(\.self)
        case .tidePools:
            // Pools are uncovered by the actual height, not by how low it is compared with the day.
            guard hour.tideHeightMeters != nil else { return nil }
            return [
                input(0.7, hour.tideHeightMeters) { Self.descending($0, best: 0, worst: 0.75) },
                input(0.25, waves) { Self.descending($0, best: 0.8, worst: 2.0) },
                input(0.05, wind) { Self.descending($0, best: 15, worst: 40) },
            ].compactMap(\.self)
        case .family:
            guard waves != nil else { return nil }
            return [
                input(0.45, waves) { Self.descending($0, best: 0.5, worst: 1.4) },
                input(0.25, wind) { Self.descending($0, best: 10, worst: 30) },
                input(0.15, hour.uvIndex) { Self.descending($0, best: 5, worst: 10) },
                input(0.15, relativeTide) { $0 },
            ].compactMap(\.self)
        }
    }

    /// The reasons worth showing for this activity.
    private func factors(for hour: HourlyConditions, tideRange: (low: Double, high: Double)) -> Set<ScoreFactor> {
        var factors: Set<ScoreFactor> = []
        if let waves = hour.waveHeightMeters {
            if activity == .surf {
                if waves < 0.7 { factors.insert(.smallSurf) }
                if (0.9...2.4).contains(waves) { factors.insert(.goodSurf) }
                if waves >= 2.8 { factors.insert(.bigWaves) }
            } else {
                if waves <= 0.8 { factors.insert(.calmWaves) }
                if waves >= 1.5 { factors.insert(.bigWaves) }
            }
        }
        if activity == .surf, let period = hour.swellPeriodSeconds ?? hour.wavePeriodSeconds, period >= 12 {
            factors.insert(.longPeriod)
        }
        if let wind = hour.windSpeedKph {
            if wind <= 12 { factors.insert(.lightWind) }
            if wind >= 25 { factors.insert(.strongWind) }
        }
        if let tide = hour.tideHeightMeters {
            switch activity {
            case .walk, .family:
                let lowness = Self.relativeLowness(tide, in: tideRange)
                if lowness >= 0.75 { factors.insert(.lowTide) }
                if lowness <= 0.25 { factors.insert(.highTide) }
            case .tidePools:
                if tide <= 0.3 { factors.insert(.lowTide) }
                if tide >= 0.75 { factors.insert(.highTide) }
            case .swim, .surf:
                break
            }
        }
        if activity == .swim, let water = hour.waterTemperatureCelsius {
            if water >= 19 { factors.insert(.warmWater) }
            if water <= 15 { factors.insert(.coldWater) }
        }
        if activity == .family, let uv = hour.uvIndex, uv >= 6 { factors.insert(.highUV) }
        return factors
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

    /// 0 at or below `worst`, 1 at or above `best`, linear between.
    static func ascending(_ value: Double, worst: Double, best: Double) -> Double {
        min(1, max(0, (value - worst) / (best - worst)))
    }

    /// 1 at the day's lowest tide, 0 at its highest.
    private static func relativeLowness(_ tide: Double, in range: (low: Double, high: Double)) -> Double {
        let span = range.high - range.low
        return span < 0.01 ? 0.5 : 1 - (tide - range.low) / span
    }
}
