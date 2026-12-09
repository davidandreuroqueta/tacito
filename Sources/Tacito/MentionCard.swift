import SwiftUI
import TacitoCore

struct MentionCard: View {
    @ObservedObject var model: PanelModel
    let mention: Mention

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Color.pink).frame(width: 7, height: 7)
                    Text(mention.reason == "question" ? L10n.text("You were asked") : L10n.text("You were mentioned"))
                        .font(.text(14, .semibold)).foregroundStyle(Color.ink)
                    Text(L10n.text("min %@", WindowRules.duration(mention.atSeconds))).font(.text(12)).monospacedDigit()
                        .foregroundStyle(Color.secondary)
                    Spacer(minLength: 0)
                    IconButton(symbol: "xmark", help: L10n.text("Remove")) { model.mention = nil }.frame(height: 18)
                }
                Text(L10n.text("“%@”", mention.text)).font(.text(13.5)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }
    }
}
