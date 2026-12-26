import CoastwatchCore
import SwiftUI

/// Weather Service alerts, today's rip current risk, and a link to the county's water quality page.
struct SafetyCard: View {
    let alerts: [HazardAlert]
    let ripCurrentRisk: RipCurrentRisk?
    /// Alerts couldn't be loaded, or only an old copy could.
    let isUnverified: Bool
    let isOftenClosed: Bool
    let isOftenUnderAdvisory: Bool
    let now: Date

    static let weatherServiceURL = URL(string: "https://www.weather.gov/sgx/")!
    static let waterQualityURL = URL(string: "https://www.sdbeachinfo.com")!

    var body: some View {
        Card(title: "Safety", systemImage: "exclamationmark.shield") {
            if isUnverified {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Couldn't check for current alerts.", systemImage: "wifi.slash")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.orange)
                    Link("Check the National Weather Service", destination: Self.weatherServiceURL)
                        .font(.subheadline)
                }
                .accessibilityIdentifier("alertsUnverified")
            }
            ForEach(alerts) { AlertRow(alert: $0, now: now) }
            if alerts.isEmpty && !isUnverified {
                Label("No weather alerts for this beach.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("noAlerts")
            }
            ripCurrentRow
            if isOftenClosed {
                Label("Often closed for sewage. Check its status before going in the water.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("oftenClosed")
            }
            if isOftenUnderAdvisory {
                Label("Often under a bacteria advisory. Check its status before going in the water.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("oftenUnderAdvisory")
            }
            Link(destination: Self.waterQualityURL) {
                Label("Water quality and closures (San Diego County)", systemImage: "drop.triangle")
            }
            .font(.subheadline)
            .accessibilityIdentifier("waterQualityLink")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("safetyCard")
    }

    private var ripCurrentRow: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let ripCurrentRisk {
                        Text("Rip current risk today: \(Text(ripCurrentRisk.label))")
                    } else {
                        Text("Rip current risk today: unavailable")
                    }
                }
                .font(.body.weight(.medium))
                if ripCurrentRisk == .high {
                    Text("Life-threatening rip currents are likely. Ask a lifeguard before going in.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: "water.waves.and.arrow.trianglehead.up")
                .foregroundStyle(ripCurrentRisk?.color ?? .secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ripCurrentRisk")
    }
}

private struct AlertRow: View {
    let alert: HazardAlert
    let now: Date

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                // The Weather Service writes these in English only.
                Text(verbatim: alert.details)
                if let instruction = alert.instruction {
                    Text(verbatim: instruction).fontWeight(.medium)
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(alert.title)
                        .font(.body.weight(.semibold))
                    Text(timing)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(alert.level == .warning ? .red : .orange)
            }
        }
        .tint(.primary)
        .accessibilityIdentifier("alert.\(alert.event)")
    }

    private var timing: LocalizedStringResource {
        if alert.start > now { return "Starts \(Format.dayAndTime(alert.start))" }
        guard let end = alert.end else { return "In effect now" }
        return "Until \(Format.dayAndTime(end))"
    }
}
