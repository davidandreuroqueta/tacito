import SwiftUI
import TacitoCore

struct PanelSection: View {
    @ObservedObject var model: PanelModel
    let panel: LivePanel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 0) {
                header
                if model.panelOpen {
                    ForEach(PanelGroup.allCases, id: \.self) { group in
                        let items = panel.items(group)
                        if !items.isEmpty { self.group(group, items) }
                    }
                    Text(L10n.text("Catches up on its own every 3 min")).font(.text(12)).foregroundStyle(
                        Color.secondary
                    ).padding(.top, 8)
                }
            }
        }
    }

    private var header: some View {
        Button {
            model.panelOpen.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(L10n.text("Panel")).font(.text(14, .semibold)).foregroundStyle(Color.ink)
                if model.panelOpen {
                    Text(L10n.text("up to %@", WindowRules.duration(panel.coveredUntil))).font(.text(12))
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
                if !model.panelOpen {
                    Text(summary).font(.text(12)).monospacedDigit().foregroundStyle(Color.secondary).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(
                    Color.secondary
                )
                .rotationEffect(.degrees(model.panelOpen ? 0 : -90))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.panelOpen ? L10n.text("Collapse the panel") : L10n.text("Expand the panel"))
    }

    private var summary: String {
        PanelGroup.allCases.map { group in
            let count = panel.items(group).count
            return "\(count) \((count == 1 ? group.singular : group.title).lowercased())"
        }.joined(separator: " · ")
    }

    private func group(_ group: PanelGroup, _ items: [PanelItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(group.title.uppercased()).font(.label).tracking(0.55).foregroundStyle(Color.secondary)
                Text("\(items.count)").font(.label).monospacedDigit().foregroundStyle(Color.secondary.opacity(0.7))
            }
            .padding(.top, 10).padding(.bottom, 2)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in row(item, group) }
        }
    }

    private func row(_ item: PanelItem, _ group: PanelGroup) -> some View {
        let key = "\(group.rawValue)·\(item.atSeconds ?? -1)·\(item.text)"
        let inserted = model.insertedPanelItems.contains(key)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(item.atSeconds.map(WindowRules.duration) ?? "").font(.text(12, .medium)).monospacedDigit()
                .foregroundStyle(Color.secondary).frame(width: 38, alignment: .leading)
            Text(item.line).font(.text(13.5)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            Button {
                if !inserted, model.onInsertFromPanel(item, group) { model.insertedPanelItems.insert(key) }
            } label: {
                Image(systemName: inserted ? "checkmark" : "plus").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(inserted ? Color.pinkText : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(inserted ? Color.soft : Color.muted))
            }
            .buttonStyle(.plain)
            .help(inserted ? L10n.text("Already in notes") : L10n.text("Insert into notes"))
            .accessibilityLabel(inserted ? L10n.text("In notes") : L10n.text("Insert into notes"))
        }
        .padding(.vertical, 4)
    }
}
