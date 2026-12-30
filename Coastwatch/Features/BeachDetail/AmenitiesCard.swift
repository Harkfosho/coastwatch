import CoastwatchCore
import SwiftUI

/// What the beach offers, and whether dogs are allowed.
struct AmenitiesCard: View {
    let beach: Beach

    var body: some View {
        Card(title: "At this beach", systemImage: "beach.umbrella") {
            // Dogs have their own row, with the rule itself.
            ForEach(BeachFeature.allCases.filter { $0 != .dogs && beach.has($0) }) { feature in
                Label { Text(feature.label) } icon: { Image(systemName: feature.symbolName) }
            }
            if beach.amenities.beachWheelchairs {
                Label("Beach wheelchairs to borrow", systemImage: "figure.roll.runningpace")
            }
            if beach.amenities.fee {
                Label("Fee to park or enter", systemImage: "parkingsign")
            }
            Label {
                Text(beach.amenities.dogs?.explanation ?? "Dog rules not confirmed. Check the signs.")
            } icon: {
                Image(systemName: BeachFeature.dogs.symbolName)
            }
            .accessibilityIdentifier("dogRule")
            Text("Lifeguard hours and seasons vary. Rules can change, so check the signs. Data from the California Coastal Commission, cities and state parks.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("amenitiesCard")
    }
}

extension BeachFeature {
    var label: LocalizedStringResource {
        switch self {
        case .dogs: "Dogs allowed"
        case .restrooms: "Restrooms"
        case .showers: "Showers"
        case .lifeguards: "Lifeguards"
        case .wheelchairAccess: "Some wheelchair access"
        case .tidePools: "Tide pools"
        }
    }

    var symbolName: String {
        switch self {
        case .dogs: "dog"
        case .restrooms: "toilet"
        case .showers: "shower"
        case .lifeguards: "lifepreserver"
        case .wheelchairAccess: "figure.roll"
        case .tidePools: "fish"
        }
    }
}

extension DogRule {
    var explanation: LocalizedStringResource {
        switch self {
        case .notAllowed: "No dogs on the beach"
        case .leashedOutsideMidday: "Leashed dogs only, before 9 AM or after 4 PM (after 6 PM from April to October)"
        case .dogBeachAtNorthEnd: "Dogs allowed at the dog beach at the north end. Check the signs elsewhere."
        case .leashedInSomeAreas: "Leashed dogs allowed in some areas. Check the signs."
        case .leashedOutsideSummer: "Leashed dogs allowed, except from June 16 to Labor Day"
        case .leashedAwayFromPier: "Leashed dogs allowed, but not near the pier"
        case .leashedNorthOfStairs: "Leashed dogs allowed, but only north of the stairs"
        }
    }
}
