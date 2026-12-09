import SwiftUI
import TacitoCore

struct PeopleView: View {
    @ObservedObject var model: PeopleModel

    var body: some View {
        if let person = model.selected { ProfileView(model: model, person: person) } else { list }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchField(text: L10n.text("Search person or email"), value: $model.filter)
            if model.loading && model.all.isEmpty {
                HStack(spacing: 8) {
                    Bars(height: 11, width: 2)
                    Text(L10n.text("Reading your meetings…")).font(.text(13))
                }
                .foregroundStyle(Color.secondary)
            }
            if let error = model.error { Text(error).font(.text(13)).foregroundStyle(Color.secondary) }
            if !model.visible.isEmpty {
                Caption(text: L10n.text("%lld people", model.visible.count))
                ListCard {
                    ForEach(Array(model.visible.prefix(200).enumerated()), id: \.element.id) { index, person in
                        if index > 0 { Rectangle().fill(Color.border).frame(height: 1) }
                        row(person)
                    }
                }
            }
        }
        .onAppear { if model.all.isEmpty { model.refresh() } }
    }

    private func row(_ person: PersonEntry) -> some View {
        Button {
            model.open(person)
        } label: {
            HStack(spacing: 10) {
                Avatar(name: person.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).font(.text(13.5, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    HStack(spacing: 6) {
                        if person.invitedToday {
                            Text(L10n.text("Today")).font(.system(size: 11, weight: .semibold)).foregroundStyle(
                                Color.pinkText
                            )
                            .padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Color.soft))
                        }
                        Text(
                            [
                                L10n.text("%lld meetings", person.meetings),
                                ShortDate.of(person.last).map { L10n.text("last %@", $0) },
                            ].compactMap { $0 }.joined(separator: " · ")
                        )
                        .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if person.knownVoice {
                    Label(L10n.text("known voice"), systemImage: "person.wave.2").font(.text(12)).foregroundStyle(
                        Color.secondary
                    )
                    .labelStyle(.titleAndIcon)
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(
                    Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
