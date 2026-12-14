import SwiftUI
import TacitoCore

struct AvatarStack: View {
    let names: [String]
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(names.prefix(3).enumerated()), id: \.offset) { index, name in
                Text(People.initials(name))
                    .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.speaker(MeetingTranscript.colorIndex(of: name, isMe: false))))
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                    .zIndex(Double(3 - index))
            }
        }
        .accessibilityHidden(true)
    }
}

struct Chip<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6) { content() }
            .font(.text(12.5)).foregroundStyle(Color.secondary)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Color.chip))
    }
}

struct SectionHeading: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.text(13, .medium)).foregroundStyle(Color.secondary)
            Spacer()
            if let trailing { Text(trailing).font(.text(12)).foregroundStyle(Color.secondary) }
        }
        .padding(.bottom, 2)
    }
}

struct MeetingRow: View {
    let meeting: SearchResult
    var showDate = false
    let open: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "text.bubble").font(.system(size: 13)).foregroundStyle(Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.chip))
                VStack(alignment: .leading, spacing: 3) {
                    Text(meeting.title).font(.text(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                    if let snippet = meeting.snippet, !snippet.isEmpty {
                        Text(snippet).font(.text(12.5)).foregroundStyle(Color.secondary).lineLimit(2)
                    } else {
                        Text(subtitle).font(.text(12.5)).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                if let people = meeting.participants, !people.isEmpty { AvatarStack(names: people) }
                Text(when).font(.text(12.5)).monospacedDigit().foregroundStyle(Color.secondary)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Color.chip : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private var when: String {
        let time = String(meeting.date.dropFirst(11).prefix(5))
        guard showDate, let day = ShortDate.of(meeting.date) else { return time }
        return day
    }

    private var subtitle: String {
        [
            meeting.app, meeting.durationMin.map { L10n.text("%lld min", $0) },
            (meeting.participants ?? []).isEmpty
                ? nil : L10n.text("%lld people", (meeting.participants ?? []).count),
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }
}
