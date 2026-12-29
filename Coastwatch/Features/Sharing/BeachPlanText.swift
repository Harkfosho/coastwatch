import CoastwatchCore
import Foundation

/// The words on a shared plan, used by both the card and the message sent with it.
extension BeachPlan {
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6846633405")!

    var dayText: String { Format.weekdayAndDate(start) }

    var timeText: String {
        end.map { Format.timeRange(start, $0) } ?? String(localized: "Low tide: \(Format.time(start))")
    }

    var details: [String] {
        var details: [String] = []
        if let low {
            // A low tide plan already shows the time as its heading.
            details.append(end == nil
                ? String(localized: "Tide \(Format.height(low.heightMeters))")
                : String(localized: "Low tide: \(Format.time(low.time)) (\(Format.height(low.heightMeters)))"))
        }
        guard let conditions else { return details }
        if let waves = conditions.waveHeightMeters {
            details.append(String(localized: "Waves \(Format.heightRange(waves))"))
        } else {
            details.append(String(localized: "Wave forecast unavailable"))
        }
        if let wind = conditions.windSpeedKph {
            details.append(String(localized: "Wind up to \(Format.windSpeed(wind))"))
        }
        if let high = conditions.highTemperatureCelsius {
            details.append(String(localized: "High \(Format.temperature(high))"))
        }
        if let rain = conditions.rainChancePercent, rain >= WeekOutlookCard.shownRainChance {
            details.append(String(localized: "Rain \(Format.percent(rain))"))
        }
        if let risk = conditions.safety?.ripCurrentRisk, risk != .high {
            details.append(String(localized: "Rip current risk: \(String(localized: risk.label))"))
        }
        return details
    }

    /// Things the person receiving the plan should see before the good news.
    var warnings: [String] {
        guard let conditions else { return [] }
        var warnings: [String] = []
        if conditions.isLimitedBySafety { warnings.append(String(localized: "Not recommended for safety")) }
        if let safety = conditions.safety {
            if safety.isUnverified { warnings.append(String(localized: "Couldn't check for current alerts.")) }
            warnings += safety.alerts.map { String(localized: $0.title) }
            if safety.ripCurrentRisk == .high { warnings.append(String(localized: "High rip current risk")) }
            if beach.hasFrequentClosures {
                warnings.append(String(localized: "Often closed for sewage. Check its status before going in the water."))
            }
            if beach.hasFrequentAdvisories {
                warnings.append(String(localized: "Often under a bacteria advisory. Check its status before going in the water."))
            }
        }
        if conditions.mayHaveRunoff { warnings.append(String(localized: "Possible rain runoff")) }
        if !beach.suits(activity) {
            warnings.append(String(localized: "This beach isn't a usual choice for this activity."))
        }
        return warnings
    }

    var notes: [String] {
        guard let conditions else {
            return [String(localized: "Only the tide is known this far ahead. Check waves, weather and rip current risk closer to the day.")]
        }
        var notes: [String] = []
        if let safety = conditions.safety, safety.ripCurrentRisk == nil {
            notes.append(String(localized: "Rip current risk isn't known yet."))
        }
        // A shared card never updates, so it says how old it is.
        if let forecastTime = conditions.forecastTime {
            notes.append(String(localized: "Forecast from \(Format.dayAndTime(forecastTime)). It can change, so check again before you go."))
        } else {
            notes.append(String(localized: "The forecast can change, so check again before you go."))
        }
        return notes
    }

    /// Everything on the card as plain text, for apps that drop the image and for VoiceOver.
    var summary: String {
        var lines = ["\(beach.name) · \(String(localized: activity.label))", "\(dayText) · \(timeText)"]
        lines += warnings.map { "⚠️ \($0)" }
        var facts = details
        if let score = conditions?.score {
            facts.insert("\(String(localized: ScoreRating(score).label)) (\(score)/100)", at: 0)
        }
        lines.append(facts.joined(separator: " · "))
        lines += notes
        return lines.joined(separator: "\n")
    }

    var message: String { "\(summary)\n\nCoastwatch: \(Self.appStoreURL.absoluteString)" }
}
