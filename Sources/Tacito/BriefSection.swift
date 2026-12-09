import SwiftUI
import TacitoCore

struct BriefSection: View {
    @ObservedObject var model: PanelModel
    let brief: Brief

    var body: some View {
        if !brief.briefMd.isEmpty { briefText }
        if !brief.openTasks.isEmpty { openTasks }
        if let last = brief.previous.first {
            history(last)
        } else if !brief.briefMd.isEmpty || model.brief != nil {
            Text(L10n.text("First meeting with these people: there is no history to tell."))
                .font(.text(12.5)).foregroundStyle(Color.secondary)
        }
    }

    private var briefText: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.text("Brief"), meta: brief.ai ? L10n.text("made by the AI") : L10n.text("no AI"))
            MarkdownLines(markdown: brief.briefMd, size: 13, color: .secondary)
            if let warning = brief.warning {
                Text(warning).font(.text(12)).foregroundStyle(Color.secondary).padding(.top, 6)
            }
        }
    }

    private var openTasks: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(
                title: L10n.text("Open tasks"), meta: L10n.text("%lld with these people", brief.openTasks.count))
            ForEach(Array(brief.openTasks.prefix(8).enumerated()), id: \.offset) { _, task in
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.text).font(.text(13.5)).foregroundStyle(Color.ink).fixedSize(
                        horizontal: false, vertical: true)
                    Text(
                        [task.owner.map { L10n.text("From %@", $0) }, task.date.flatMap(After.taskDate), task.title]
                            .compactMap { $0 }.joined(separator: " · ")
                    )
                    .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                }
                .padding(.vertical, 5)
            }
        }
    }

    private func history(_ last: PreviousMeeting) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.text("Last time"), meta: After.taskDate(String(last.date.prefix(10))) ?? last.date)
            {
                LinkText(text: L10n.text("Open")) { model.onOpenPrevious(last.folder) }
            }
            ForEach(brief.previous.prefix(3), id: \.self) { meeting in
                Text("• \(meeting.title)" + (After.taskDate(String(meeting.date.prefix(10))).map { " · \($0)" } ?? ""))
                    .font(.text(13)).foregroundStyle(Color.secondary).lineLimit(1).padding(.vertical, 2)
            }
        }
    }
}
