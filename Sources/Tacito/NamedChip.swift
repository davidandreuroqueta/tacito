import SwiftUI
import TacitoCore

struct NamedChip: View {
    @ObservedObject var model: PanelModel
    let mention: Mention

    var body: some View {
        Button {
            model.mention = mention
            model.tab = .live
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.wave.2.fill").font(.system(size: 11, weight: .semibold))
                Text(NamedNotice.chip(mention)).font(.text(12.5, .semibold)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .padding(.leading, 9).padding(.trailing, 10).frame(height: 26)
            .background(Capsule().fill(Color.pink))
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .help(L10n.text("Show the sentence in Live"))
        .accessibilityLabel(NamedNotice.chip(mention))
    }
}
