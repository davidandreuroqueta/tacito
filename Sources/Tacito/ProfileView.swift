import SwiftUI
import TacitoCore

struct ProfileView: View {
    @ObservedObject var model: PeopleModel
    let person: PersonEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: model.back) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    Text(L10n.text("People")).font(.text(13, .semibold))
                }
                .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            HStack(spacing: 14) {
                Avatar(name: person.name, large: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(person.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    Text(subtitle).font(.text(13)).foregroundStyle(Color.secondary).lineLimit(2)
                }
            }
            if model.profileLoading {
                HStack(spacing: 8) {
                    Bars(height: 11, width: 2)
                    Text(L10n.text("Loading the profile…")).font(.text(13))
                }.foregroundStyle(Color.secondary)
            }
            if let error = model.profileError {
                Text(error).font(.text(12.5)).foregroundStyle(Color.brandError).fixedSize(
                    horizontal: false, vertical: true)
            }
            if let profile = model.profile { content(profile) }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let email = person.email { parts.append(email) }
        if let others = model.profile?.seenAs.filter({ $0 != person.name && $0 != person.email }).first {
            parts.append(L10n.text("also “%@”", others))
        }
        return parts.isEmpty ? L10n.text("No known email") : parts.joined(separator: " · ")
    }

    @ViewBuilder private func content(_ profile: PersonProfile) -> some View {
        HStack(spacing: 8) {
            figure(
                "\(profile.totalMeetings)", profile.totalMeetings == 1 ? L10n.text("meeting") : L10n.text("meetings"))
            figure("\(model.tasks.filter { !$0.done }.count)", L10n.text("open tasks"))
            figure(ShortDate.of(profile.first) ?? "—", L10n.text("first time"))
        }
        Caption(text: L10n.text("Known voice"))
        voice
        if !model.tasks.isEmpty {
            Caption(text: L10n.text("Pending tasks"))
            ListCard {
                ForEach(Array(model.tasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { Rectangle().fill(Color.border).frame(height: 1) }
                    taskRow(task)
                }
            }
        }
        if !profile.meetings.isEmpty {
            Caption(
                text: L10n.text(
                    "Meetings with %@", person.name.split(separator: " ").first.map(String.init) ?? person.name))
            ListCard {
                ForEach(Array(profile.meetings.enumerated()), id: \.element.folder) { index, meeting in
                    if index > 0 { Rectangle().fill(Color.border).frame(height: 1) }
                    meetingRow(meeting)
                }
            }
        }
    }

    private func figure(_ value: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(Color.ink)
            Text(text).font(.text(12)).foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).strokeBorder(Color.border))
    }

    @ViewBuilder private var voice: some View {
        ListCard {
            HStack(spacing: 10) {
                if model.voice != nil {
                    Button(action: model.playSample) {
                        Image(systemName: model.playing ? "stop.fill" : "play.fill").font(.system(size: 11))
                            .foregroundStyle(Color.white).frame(width: 30, height: 30).background(
                                Circle().fill(Color.ink))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        model.playing ? L10n.text("Stop") : L10n.text("Listen to a few seconds of their voice"))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        model.embeddings > 0
                            ? L10n.text("Recognized on its own")
                            : (model.voice != nil
                                ? L10n.text("Named by hand") : L10n.text("I do not know their voice yet"))
                    )
                    .font(.text(13.5, .semibold)).foregroundStyle(Color.ink)
                    Text(
                        model.embeddings > 0
                            ? L10n.text("%lld samples learned · stays on this Mac", model.embeddings)
                            : L10n.text("Name it in Voices after the next meeting.")
                    )
                    .font(.text(12)).foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
    }

    private func taskRow(_ task: ProfileTask) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if task.number != nil {
                Checkbox(checked: task.done, help: L10n.text("Task done")) { model.mark(task) }
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            } else {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 5, height: 5).frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(task.task.text).font(.text(13.5)).foregroundStyle(task.done ? Color.secondary : Color.ink)
                    .strikethrough(task.done, color: .secondary).fixedSize(horizontal: false, vertical: true)
                Text(
                    [task.task.owner.map { L10n.text("From %@", $0) }, task.task.title, ShortDate.of(task.task.date)]
                        .compactMap { $0 }.joined(separator: " · ")
                )
                .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func meetingRow(_ meeting: PersonMeeting) -> some View {
        HStack(spacing: 8) {
            Button {
                model.openMeeting(meeting.folder)
            } label: {
                HStack(spacing: 10) {
                    Text(ShortDate.of(meeting.date) ?? "").font(.text(13, .semibold)).monospacedDigit()
                        .foregroundStyle(Color.ink).frame(width: 46, alignment: .leading)
                    Text(meeting.title).font(.text(13.5)).foregroundStyle(Color.ink).lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if model.withVoices.contains(meeting.folder) {
                IconButton(symbol: "person.2.wave.2", help: L10n.text("Voices: listen and name")) {
                    model.openVoices(meeting.folder, meeting.title)
                }
            }
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
    }
}
