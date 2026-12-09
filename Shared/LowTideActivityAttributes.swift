import ActivityKit
import Foundation

/// A Live Activity that counts down to the next low tide at one beach.
struct LowTideActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let lowTideTime: Date
        let heightMeters: Double
    }

    let beachID: String
    let beachName: String
}
