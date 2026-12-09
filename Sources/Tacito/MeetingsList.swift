import SwiftUI
import TacitoCore

struct MeetingsList: View {
    @ObservedObject var model: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchField(text: L10n.text("Search meetings: person, topic, phrase…"), value: $model.searchQuery) {
                model.searchText(model.searchQuery.trimmingCharacters(in: .whitespaces))
            }
            if model.searching {
                HStack(spacing: 8) {
                    Bars(height: 11, width: 2)
                    Text(L10n.text("Searching…")).font(.text(13))
                }.foregroundStyle(Color.secondary)
            }
            if let results = model.results {
                Caption(
                    text: !model.searchError.isEmpty
                        ? model.searchError
                        : (results.isEmpty ? L10n.text("No results") : L10n.text("%lld results", results.count)))
                if !results.isEmpty { list(results, withDate: true) }
            } else {
                let today = FolderNames.day(Date())
                let todayMeetings = model.recent.filter { $0.date.hasPrefix(today) }
                let before = model.recent.filter { !$0.date.hasPrefix(today) }
                if model.recent.isEmpty {
                    Text(L10n.text("No meetings yet. I will ask you when the first one starts.")).font(.text(13))
                        .foregroundStyle(Color.secondary)
                }
                if !todayMeetings.isEmpty {
                    Caption(text: L10n.text("Today"))
                    list(todayMeetings, withDate: false)
                }
                if !before.isEmpty {
                    Caption(text: L10n.text("Earlier"))
                    list(before, withDate: true)
                }
            }
        }
    }

    private func list(_ meetings: [SearchResult], withDate: Bool) -> some View {
        ListCard {
            ForEach(Array(meetings.enumerated()), id: \.element.id) { index, meeting in
                if index > 0 { Rectangle().fill(Color.border).frame(height: 1) }
                row(meeting, withDate: withDate)
            }
        }
    }

    private func row(_ meeting: SearchResult, withDate: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                model.openMeeting(meeting)
            } label: {
                HStack(spacing: 10) {
                    Text(
                        withDate
                            ? (ShortDate.of(meeting.date) ?? "") : String(meeting.date.dropFirst(11).prefix(5))
                    )
                    .font(.text(13, .semibold)).monospacedDigit().foregroundStyle(Color.ink)
                    .frame(width: 46, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meeting.title).font(.text(13.5, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        Text(
                            [
                                meeting.app, meeting.durationMin.map { L10n.text("%lld min", $0) },
                                (meeting.participants ?? []).isEmpty
                                    ? nil : L10n.text("%lld people", (meeting.participants ?? []).count),
                            ]
                            .compactMap { $0 }.joined(separator: " · ")
                        )
                        .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                        if let snippet = meeting.snippet, !snippet.isEmpty {
                            Text(snippet).font(.text(12)).foregroundStyle(Color.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if meeting.hasVoices {
                IconButton(
                    symbol: "person.2.wave.2", help: L10n.text("Voices: listen and name who is speaking")
                ) { model.openVoices(meeting) }
            }
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 8)
    }
}
