import CoastwatchCore
import SwiftUI

/// The plans to offer when the share sheet opens.
struct PlanChoice: Identifiable {
    let id = UUID()
    let plans: [BeachPlan]
}

/// Shows the card before it's sent, with a choice of day when there's more than one.
struct SharePlanSheet: View {
    let plans: [BeachPlan]
    @State private var selectedID: String?
    @Environment(\.dismiss) private var dismiss

    private var plan: BeachPlan? { plans.first { $0.id == selectedID } ?? plans.first }

    var body: some View {
        NavigationStack {
            Group {
                if let plan {
                    content(plan)
                } else {
                    ContentUnavailableView("Nothing to share yet", systemImage: "calendar.badge.exclamationmark",
                                           description: Text("There's no good window for this activity in the days ahead."))
                }
            }
            .navigationTitle("Share a plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func content(_ plan: BeachPlan) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if plans.count > 1 {
                    // A menu picker on its own clips its label at the largest text sizes.
                    Menu {
                        Picker("Day", selection: Binding(get: { plan.id }, set: { selectedID = $0 })) {
                            ForEach(plans) { Text(verbatim: $0.dayText).tag($0.id) }
                        }
                    } label: {
                        HStack {
                            Text(verbatim: plan.dayText)
                            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        }
                    }
                    .accessibilityLabel("Day")
                    .accessibilityValue(Text(verbatim: plan.dayText))
                    .accessibilityIdentifier("planDay")
                }
                BeachPlanCard(plan: plan)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: plan.summary))
                    .accessibilityIdentifier("planCard")
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            ShareButton(plan: plan)
                .padding()
                .background(.bar)
        }
    }
}

private struct ShareButton: View {
    let plan: BeachPlan
    @State private var image: BeachPlanImage?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, subject: Text(verbatim: plan.beach.name), message: Text(verbatim: plan.message),
                          preview: SharePreview(Text(verbatim: "\(plan.beach.name) · \(plan.dayText)"), image: image.preview)) { label }
            } else {
                // The words still work if the picture couldn't be drawn.
                ShareLink(item: plan.message, subject: Text(verbatim: plan.beach.name)) { label }
            }
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("shareCardButton")
        .onChange(of: plan, initial: true) { image = BeachPlanImage(plan) }
    }

    private var label: some View {
        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
    }
}
