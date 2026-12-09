import SwiftUI
import TacitoCore

struct MainView: View {
    @ObservedObject var model: MainModel

    var body: some View {
        VStack(spacing: 0) {
            MainHeader(model: model)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            tabs.padding(.horizontal, 18)
            if !model.error.isEmpty {
                Label(model.error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 10)
            }
            content.frame(maxHeight: .infinity, alignment: .top)
            HStack {
                Text(
                    model.section == .people
                        ? L10n.text("Voices and profiles stay on this Mac") : L10n.text("Also in the menu bar icon")
                )
                .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if model.section == .meetings { Button(L10n.text("Open folder")) { model.openFolder() } }
                Button(L10n.text("Quit Tácito")) { model.quit() }
            }
            .padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 8)
        }
        .frame(width: 480, height: 660)
        .background(Color.background)
        .environment(\.colorScheme, .light)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(MainSection.allCases, id: \.self) { section in
                let selected = section == model.section
                Button {
                    model.section = section
                } label: {
                    HStack(spacing: 5) {
                        Text(section.title).font(.text(13, selected ? .semibold : .medium))
                        if section == .settings && !selected && model.missingPermission {
                            Circle().fill(Color.pink).frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: Brand.Radius.tab, style: .continuous).fill(
                            selected ? Color.ink : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.ink.opacity(0.065)))
    }

    @ViewBuilder private var content: some View {
        switch model.section {
        case .meetings:
            ScrollView { MeetingsList(model: model).padding(.horizontal, 18).padding(.vertical, 14) }
        case .people:
            ScrollView { PeopleView(model: model.people).padding(.horizontal, 18).padding(.vertical, 14) }
        case .settings:
            SettingsForm(model: model)
        }
    }
}
