import SwiftUI
import TacitoCore

struct MeetingsPage: View {
    @ObservedObject var model: MainModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline) {
                    Text(MainSection.meetings.title).font(.system(size: 26, weight: .medium)).foregroundStyle(
                        Color.ink)
                    Spacer()
                    Button {
                        model.openFolder()
                    } label: {
                        Label(L10n.text("Open folder"), systemImage: "folder").font(.text(12.5, .medium))
                            .foregroundStyle(Color.ink).padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule(style: .circular).strokeBorder(Color.hairline))
                    }
                    .buttonStyle(.plain)
                }
                if model.searching {
                    HStack(spacing: 8) {
                        Bars(height: 11, width: 2)
                        Text(L10n.text("Searching…")).font(.text(13))
                    }
                    .foregroundStyle(Color.secondary)
                }
                if let results = model.results {
                    resultList(results)
                } else if model.recent.isEmpty {
                    Text(L10n.text("No meetings yet. I will ask you when the first one starts."))
                        .font(.text(13.5)).foregroundStyle(Color.secondary)
                } else {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeading(title: label(group.label), trailing: String(group.meetings.count))
                            ForEach(group.meetings) { meeting in
                                MeetingRow(meeting: meeting) { model.openMeeting(meeting) }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40).padding(.top, 34).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
    }

    private func resultList(_ results: [SearchResult]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionHeading(
                    title: !model.searchError.isEmpty
                        ? model.searchError
                        : (results.isEmpty
                            ? L10n.text("No results for “%@”", model.searchQuery)
                            : L10n.text("%lld results", results.count)),
                    trailing: "“\(model.searchQuery)”")
                Button(L10n.text("Clear")) {
                    model.searchQuery = ""
                    model.searchText("")
                }
                .buttonStyle(.plain).font(.text(12.5, .medium)).foregroundStyle(Color.ink)
            }
            ForEach(results) { meeting in
                MeetingRow(meeting: meeting, showDate: true) { model.openMeeting(meeting) }
            }
        }
    }

    private var groups: [DayGroup] {
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
        return MeetingDays.group(model.recent, today: FolderNames.day(now), yesterday: FolderNames.day(yesterday))
    }

    private static let days = FolderNames.fixedFormat("yyyy-MM-dd")

    private func label(_ label: DayGroup.Label) -> String {
        switch label {
        case .today: return L10n.text("Today")
        case .yesterday: return L10n.text("Yesterday")
        case .day(let day):
            guard let date = Self.days.date(from: day) else { return day }
            return date.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedFirst
        }
    }
}
