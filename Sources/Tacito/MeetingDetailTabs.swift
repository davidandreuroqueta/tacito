import SwiftUI
import TacitoCore

struct NotesTabView: View {
    @ObservedObject var model: MeetingDetailModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if Notes.hasContent(model.notes) {
                    MarkdownLines(markdown: model.notes, size: 14.5)
                } else {
                    EmptyState(
                        symbol: "square.and.pencil", title: L10n.text("No notes for this meeting"),
                        text: L10n.text("Your notes go in ink; the AI never changes them."),
                        button: L10n.text("Write notes"), action: model.onEditNotes)
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
    }
}

struct SummaryTabView: View {
    @ObservedObject var model: MeetingDetailModel
    @ObservedObject var panel: PanelModel

    var body: some View {
        if panel.meetingSummary != nil {
            StructuredAfter(model: panel).frame(maxWidth: 848).frame(maxWidth: .infinity).background(Color.white)
        } else if let summary = panel.summary {
            ScrollView {
                MarkdownLines(markdown: summary, size: 14.5)
                    .frame(maxWidth: 820, alignment: .leading)
                    .padding(.horizontal, 40).padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            }
        } else {
            missing.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 24)
        }
    }

    private var missing: EmptyState {
        let header = model.header
        switch header?.busy == true ? nil : header?.processing.problem {
        case .summary(let reason):
            return EmptyState(
                symbol: "exclamationmark.triangle", title: L10n.text("The summary failed"), text: reason,
                button: L10n.text("Retry"), action: { model.onProcess(false) })
        case .transcription(let reason):
            return EmptyState(
                symbol: "exclamationmark.triangle", title: L10n.text("The transcription failed"), text: reason,
                button: L10n.text("Process again"), action: { model.onProcess(true) })
        case nil:
            return EmptyState(
                symbol: "sparkles", title: L10n.text("No summary yet"),
                text: header?.processing.state == .transcribed
                    ? L10n.text("The summary is made after the transcript. Ask Tácito on the right in the meantime.")
                    : L10n.text("I will write it when the meeting is transcribed."),
                button: nil, action: {})
        }
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let text: String
    let button: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(Color.secondary)
            Text(title).font(.text(15, .medium)).foregroundStyle(Color.ink)
            Text(text).font(.text(13)).foregroundStyle(Color.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let button {
                Button(action: action) {
                    Text(button).font(.text(13, .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(Color.ink))
                }
                .buttonStyle(.plain).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}
