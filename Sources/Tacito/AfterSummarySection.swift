import SwiftUI
import TacitoCore

struct AfterSummarySection: View {
    @ObservedObject var model: PanelModel
    let summary: MeetingSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.text("Summary"), meta: L10n.text("made from your notes and the transcript"))
            HStack(spacing: 14) {
                legend(.ink, L10n.text("Your notes"))
                legend(.secondary, L10n.text("Added by the AI"))
            }
            .padding(.bottom, 6)
            ForEach(Array(summary.sections.enumerated()), id: \.offset) { _, section in
                Text(section.title.uppercased()).font(.label).tracking(0.55).foregroundStyle(Color.secondary)
                    .padding(.top, 10).padding(.bottom, 3)
                ForEach(Array(section.points.enumerated()), id: \.offset) { index, point in
                    row(point, sub: point.author == .ai && index > 0 && section.points[index - 1].author == .notes)
                }
            }
            if !summary.untouchedGoals.isEmpty { untouchedGoals }
            HStack(spacing: 16) {
                if model.hasTranscript {
                    LinkText(text: L10n.text("Open transcript"), action: model.onOpenTranscript)
                }
                LinkText(text: L10n.text("Open folder"), action: model.onOpenFolder)
            }
            .padding(.top, 14)
        }
    }

    @ViewBuilder private var untouchedGoals: some View {
        Text(L10n.text("UNTOUCHED GOALS")).font(.label).tracking(0.55).foregroundStyle(Color.pinkText)
            .padding(.top, 12).padding(.bottom, 3)
        ForEach(summary.untouchedGoals, id: \.self) { goal in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Color.pink).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) {
                    $0[.bottom] + 3.5
                }
                Text(goal).font(.text(13.5)).foregroundStyle(Color.ink).fixedSize(
                    horizontal: false, vertical: true)
            }
            .padding(.vertical, 3)
        }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 9, height: 9)
            Text(label).font(.text(12)).foregroundStyle(Color.secondary)
        }
    }

    private func row(_ point: SummaryPoint, sub: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(point.text)
                .font(.text(13.5, point.author == .notes ? .medium : .regular))
                .foregroundStyle(point.author == .notes ? Color.ink : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let atSeconds = point.atSeconds {
                PlayAtButton(atSeconds: atSeconds, key: "p\(atSeconds)·\(point.text)", model: model)
            }
        }
        .padding(.leading, sub ? 14 : 0).padding(.vertical, 4)
    }
}
