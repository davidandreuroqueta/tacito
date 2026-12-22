import SwiftUI
import TacitoCore

struct TranscriptRow: View {
    let turn: Turn
    let playing: Bool
    let current: Bool
    let playable: Bool
    let play: () -> Void
    let pause: () -> Void
    let onScroll: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Circle().fill(Color.speaker(MeetingTranscript.colorIndex(of: turn.speaker, isMe: turn.isMe)))
                    .frame(width: 10, height: 10)
                Text(turn.speaker).font(.text(13, .medium)).foregroundStyle(Color.ink)
                time
            }
            Text(turn.text).font(.text(14.5)).foregroundStyle(Color.ink).lineSpacing(2)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .background { if playable { SelectableTextClick(clicked: play) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if current {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.chip)
                    .background(PlayingTurnWatcher(onScroll: onScroll))
                    .padding(.horizontal, -14).padding(.vertical, -9)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if playable { play() } }
    }

    private var time: some View {
        Button(action: playing ? pause : play) {
            HStack(spacing: 3) {
                if playable { Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 8)) }
                Text(WindowRules.duration(turn.start)).font(.text(12)).monospacedDigit()
            }
            .foregroundStyle(current ? Color.white : Color.secondary)
            .padding(.horizontal, 7).frame(height: 20)
            .background(Capsule().fill(current ? Color.ink : Color.chip))
        }
        .buttonStyle(.plain)
        .disabled(!playable)
        .help(playing ? L10n.text("Pause") : L10n.text("Listen from here"))
        .accessibilityLabel(
            playing ? L10n.text("Pause") : L10n.text("Listen from minute %@", WindowRules.duration(turn.start)))
    }
}
