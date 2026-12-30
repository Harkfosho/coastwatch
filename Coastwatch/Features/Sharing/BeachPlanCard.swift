import CoastwatchCore
import CoreTransferable
import SwiftUI

/// The picture sent to friends. Always light, so it looks the same to everyone who receives it.
struct BeachPlanCard: View {
    let plan: BeachPlan

    private static let ink = Color(red: 0.07, green: 0.16, blue: 0.24)
    private static let sea = Color(red: 0.02, green: 0.36, blue: 0.49)
    /// Dark enough to read on white, unlike the system orange.
    private static let caution = Color(red: 0.66, green: 0.25, blue: 0)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Label { Text(plan.activity.label) } icon: { Image(systemName: plan.activity.symbolName) }
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: plan.beach.name)
                    .font(.title.bold())
                Text(verbatim: plan.beach.neighborhood)
                    .font(.subheadline)
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.sea)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: plan.dayText)
                        .font(.headline)
                    Text(verbatim: plan.timeText)
                        .font(.title2.bold())
                    if let score = plan.conditions?.score {
                        let rating = ScoreRating(score)
                        Text(verbatim: "\(String(localized: rating.label)) · \(score)/100")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(rating.color.opacity(0.22), in: Capsule())
                            .padding(.top, 4)
                    }
                }
                ForEach(plan.warnings, id: \.self) { warning in
                    Label { Text(verbatim: warning) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Self.caution)
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.details, id: \.self) { Text(verbatim: $0) }
                }
                .font(.body)
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.notes, id: \.self) { Text(verbatim: $0) }
                    Text(verbatim: "Coastwatch").fontWeight(.semibold)
                }
                .font(.footnote)
                .foregroundStyle(Self.ink.opacity(0.75))
            }
            .foregroundStyle(Self.ink)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}

/// A rendered card as a PNG file.
struct BeachPlanImage: Transferable {
    let png: Data
    let preview: Image

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName("Coastwatch.png")
    }

    /// Nil if the card can't be drawn. Uses the standard text size, so the picture has the same
    /// layout whatever the sender's settings.
    @MainActor
    init?(_ plan: BeachPlan) {
        let renderer = ImageRenderer(content: BeachPlanCard(plan: plan)
            .frame(width: 360)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let png = image.pngData() else {
            AppLog.navigation.error("Couldn't draw the plan card for \(plan.id, privacy: .public)")
            return nil
        }
        self.png = png
        self.preview = Image(uiImage: image)
    }
}
