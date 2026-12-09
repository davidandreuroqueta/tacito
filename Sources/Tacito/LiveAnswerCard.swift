import SwiftUI
import TacitoCore

struct LiveAnswerCard: View {
    @ObservedObject var model: PanelModel
    let answer: LiveAnswer

    var body: some View {
        let inserted = model.insertedAnswers.contains(PanelModel.key(answer))
        return CardContainer {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(answer.title).font(.text(14, .semibold)).foregroundStyle(Color.ink).lineLimit(2)
                    Text(answer.meta).font(.text(12)).monospacedDigit().foregroundStyle(Color.secondary).lineLimit(1)
                }
                .padding(.bottom, 6)
                MarkdownLines(markdown: answer.answer)
                Rectangle().fill(Color.border).frame(height: 1).padding(.top, 8)
                HStack(spacing: 8) {
                    if let atSeconds = answer.atSeconds {
                        Text(L10n.text("Minute %@", WindowRules.duration(atSeconds))).font(.text(12)).monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer()
                    if inserted { insertedBadge } else { insertLink }
                }
                .padding(.top, 8)
            }
        }
    }

    private var insertedBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
            Text(L10n.text("In notes")).font(.text(12.5, .semibold))
        }
        .foregroundStyle(Color.pinkText)
        .padding(.horizontal, 8).frame(height: 22)
        .background(Capsule().fill(Color.soft))
    }

    private var insertLink: some View {
        LinkText(text: L10n.text("Insert into notes")) {
            if model.onInsert(answer) { model.insertedAnswers.insert(PanelModel.key(answer)) }
        }
    }
}
