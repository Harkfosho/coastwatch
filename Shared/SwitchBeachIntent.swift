import AppIntents
import CoastwatchCore
import WidgetKit

enum WidgetKind {
    static let tides = "TideWidget"
    static let beachSwitcher = "BeachSwitcherWidget"
}

enum SwitchDirection: String, AppEnum {
    case previous, next

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Direction"
    static let caseDisplayRepresentations: [SwitchDirection: DisplayRepresentation] = [
        .previous: "Previous beach",
        .next: "Next beach",
    ]

    var coreDirection: BeachSwitcher.Direction {
        switch self {
        case .previous: .previous
        case .next: .next
        }
    }
}

/// Runs when an arrow on the beach-switcher widget is tapped. Hidden from Shortcuts:
/// it only makes sense from the widget.
struct SwitchBeachIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Beach"
    static let isDiscoverable = false

    @Parameter(title: "Direction")
    var direction: SwitchDirection

    init() {}

    init(direction: SwitchDirection) {
        self.direction = direction
    }

    func perform() async throws -> some IntentResult {
        BeachSwitcher.move(direction.coreDirection, in: AppGroup.userDefaults)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.beachSwitcher)
        return .result()
    }
}
