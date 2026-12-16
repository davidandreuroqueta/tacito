import SwiftUI
import TacitoCore

struct AfterView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        if model.meetingSummary != nil { StructuredAfter(model: model) } else { summaryMarkdown }
    }

    private var summaryMarkdown: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.text("Summary")).font(.text(14, .semibold)).foregroundStyle(Color.ink)
                    Text(L10n.text("made from your notes and the transcript")).font(.text(12)).foregroundStyle(
                        Color.secondary)
                }
                .padding(.bottom, 8)
                if let summary = model.summary { MarkdownLines(markdown: summary) }
                AfterSendSection(model: model).padding(.top, 18)
                HStack(spacing: 16) {
                    if model.hasTranscript {
                        LinkText(text: L10n.text("Open transcript"), action: model.onOpenTranscript)
                    }
                    LinkText(text: L10n.text("Open folder"), action: model.onOpenFolder)
                }
                .padding(.top, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 16)
        }
        .background(Color.white)
    }
}
