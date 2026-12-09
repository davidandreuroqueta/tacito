import SwiftUI
import TacitoCore

struct CardRow: View {
    let cards: [Card]
    @ObservedObject var model: PanelModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(cards, id: \.key) { card in
                    if let link = card.link {
                        Button {
                            open(link)
                        } label: {
                            tile(card)
                        }.buttonStyle(.plain).help(L10n.text("Open"))
                    } else {
                        tile(card)
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func open(_ url: URL) {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
        model.onOpenURL(url)
    }

    private func tile(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(card.id).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(
                    Color.secondary
                ).lineLimit(1)
                Spacer(minLength: 0)
                if let atSeconds = card.atSeconds {
                    Text(WindowRules.duration(atSeconds)).font(.text(11)).monospacedDigit().foregroundStyle(
                        Color.secondary)
                }
                if card.link != nil {
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold)).foregroundStyle(
                        Color.secondary)
                }
            }
            if card.state != .pending { detail(card) }
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .frame(width: 208, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).strokeBorder(Color.border))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func detail(_ card: Card) -> some View {
        if card.state == .error {
            Text(card.subtitle ?? L10n.text("No data")).font(.text(12)).foregroundStyle(Color.secondary)
        } else {
            if let title = card.title {
                Text(title).font(.text(12.5, .semibold)).foregroundStyle(Color.ink).lineLimit(2).fixedSize(
                    horizontal: false, vertical: true)
            }
            if let subtitle = card.subtitle {
                Text(subtitle).font(.text(11.5)).foregroundStyle(Color.secondary).lineLimit(1)
            }
            ForEach(Array(card.fields.enumerated()), id: \.offset) { _, field in
                (Text(field.label + " ").foregroundStyle(Color.secondary)
                    + Text(field.value).fontWeight(.semibold).foregroundStyle(Color.ink))
                    .font(.text(12)).monospacedDigit().lineLimit(1)
            }
        }
    }
}
