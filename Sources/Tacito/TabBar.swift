import SwiftUI
import TacitoCore

struct TabBar: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(model.tabs, id: \.self) { tab in
                let selected = tab == model.tab
                Button {
                    model.tab = tab
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.title).font(.text(13, selected ? .semibold : .medium))
                        if !selected && hasBadge(tab) {
                            Circle().fill(Color.pink).frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: Brand.Radius.tab, style: .continuous)
                            .fill(selected ? Color.ink : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.ink.opacity(0.065)))
        .padding(.trailing, 2)
    }

    private func hasBadge(_ tab: NotesTab) -> Bool {
        (tab == .live && model.thinking != nil) || (tab == .before && model.goalsNotice)
    }
}
