import SwiftUI
import TacitoCore

struct HomeView: View {
    @ObservedObject var model: MainModel
    @State private var minute = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(greeting).font(.system(size: 30, weight: .medium)).foregroundStyle(Color.ink)
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedFirst)
                        .font(.text(14)).foregroundStyle(Color.secondary)
                }
                SuggestionChips(assistant: model.assistant) { model.assistantOpen = true }
                upcoming
                latest
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40).padding(.top, 38).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .onAppear { model.refreshUpcoming() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                minute = Date()
            }
        }
    }

    private var greeting: String {
        let name = model.userName.split(separator: " ").first.map(String.init) ?? ""
        switch Greeting.moment(hour: Calendar.current.component(.hour, from: minute)) {
        case .morning: return name.isEmpty ? L10n.text("Good morning") : L10n.text("Good morning, %@", name)
        case .afternoon: return name.isEmpty ? L10n.text("Good afternoon") : L10n.text("Good afternoon, %@", name)
        case .evening: return name.isEmpty ? L10n.text("Good evening") : L10n.text("Good evening, %@", name)
        }
    }

    @ViewBuilder private var upcoming: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeading(title: L10n.text("Upcoming"))
            if model.upcoming.isEmpty {
                Text(L10n.text("Nothing else in your calendar today or tomorrow."))
                    .font(.text(13)).foregroundStyle(Color.secondary).padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.upcoming.enumerated()), id: \.offset) { _, event in eventRow(event) }
                }
            }
        }
    }

    private func eventRow(_ event: DayEvent) -> some View {
        let now = max(minute, Date())
        let live = event.start <= now && event.end > now
        let tomorrow = Calendar.current.isDateInTomorrow(event.start)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.start.formatted(date: .omitted, time: .shortened))
                    .font(.text(13, .medium)).monospacedDigit().foregroundStyle(Color.ink)
                Text(tomorrow ? L10n.text("Tomorrow") : L10n.text("Today")).font(.text(11.5)).foregroundStyle(
                    Color.secondary)
            }
            .frame(width: 70, alignment: .leading)
            Rectangle().fill(live ? Color.pink : Color.hairline).frame(width: 2, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.text(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                Text(
                    event.participants.isEmpty
                        ? L10n.text("%lld min", Int(event.end.timeIntervalSince(event.start) / 60))
                        : event.participants.prefix(3).joined(separator: ", ")
                )
                .font(.text(12.5)).foregroundStyle(Color.secondary).lineLimit(1)
            }
            Spacer()
            if live {
                Text(L10n.text("Now")).font(.text(11.5, .semibold)).foregroundStyle(Color.pinkText)
                    .padding(.horizontal, 8).frame(height: 22).background(Capsule().fill(Color.soft))
            }
            if !event.participants.isEmpty { AvatarStack(names: event.participants) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    @ViewBuilder private var latest: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeading(title: L10n.text("Latest"))
            if model.recent.isEmpty {
                Text(L10n.text("No meetings yet. I will ask you when the first one starts."))
                    .font(.text(13)).foregroundStyle(Color.secondary).padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.recent.prefix(8)) { meeting in
                        MeetingRow(meeting: meeting, showDate: true) { model.openMeeting(meeting) }
                    }
                }
                Button(L10n.text("All meetings")) { model.section = .meetings }
                    .buttonStyle(.plain).font(.text(13, .medium)).foregroundStyle(Color.ink)
                    .padding(.leading, 12).padding(.top, 4)
            }
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct SuggestionChips: View {
    @ObservedObject var assistant: AssistantModel
    let reveal: () -> Void

    var body: some View {
        let questions = [
            L10n.text("What did we agree in my last meeting?"),
            L10n.text("Which tasks are still open?"),
            L10n.text("What happened this week?"),
        ]
        HStack(spacing: 8) {
            ForEach(questions, id: \.self) { question in
                Button {
                    reveal()
                    assistant.input = question
                    assistant.submit()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkle").font(.system(size: 11))
                        Text(question).font(.text(12.5)).lineLimit(1)
                    }
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(Color.white))
                    .overlay(Capsule(style: .circular).strokeBorder(Color.hairline))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(assistant.thinking)
            }
        }
    }
}
