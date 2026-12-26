import CoastwatchCore
import SwiftUI

/// A row of chips that choose what the beach is scored for.
struct ActivityPicker: View {
    let selection: BeachActivity
    let select: (BeachActivity) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(BeachActivity.allCases) { activity in
                    let isSelected = activity == selection
                    Button {
                        select(activity)
                    } label: {
                        // Not a Label: lists widen the gap between a label's icon and title.
                        HStack(spacing: 8) {
                            Image(systemName: activity.symbolName).accessibilityHidden(true)
                            Text(activity.label)
                        }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .background(isSelected ? Color.indigo : Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("activity.\(activity.rawValue)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Activity"))
    }
}
