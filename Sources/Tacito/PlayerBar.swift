import SwiftUI
import TacitoCore

struct PlayerBar: View {
    @ObservedObject var player: MeetingPlayer
    let alwaysShown: Bool

    var body: some View {
        if player.session.available, alwaysShown || player.session.started {
            VStack(spacing: 0) {
                Rectangle().fill(Color.hairline).frame(height: 1)
                HStack(spacing: 14) {
                    controls
                    PlaybackPosition(clock: player.clock, duration: player.session.duration) {
                        player.seek(to: $0)
                    }
                    speed
                }
                .frame(maxWidth: 820).padding(.horizontal, 40).frame(height: 56)
            }
            .background(Color.white)
            .background(SelectableTextSpace { player.toggle() })
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "gobackward.10", help: L10n.text("Back 10 seconds")) {
                player.jump(by: -ReadingSession.jump)
            }
            Button {
                player.toggle()
            } label: {
                Image(systemName: player.session.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Circle().fill(Color.ink)).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help(playLabel)
            .accessibilityLabel(playLabel)
            IconButton(symbol: "goforward.10", help: L10n.text("Forward 10 seconds")) {
                player.jump(by: ReadingSession.jump)
            }
        }
    }

    private var playLabel: String { player.session.playing ? L10n.text("Pause") : L10n.text("Play") }

    private var speed: some View {
        Menu {
            Picker(L10n.text("Playback speed"), selection: selectedSpeed) {
                ForEach(PlaybackSpeed.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Text(player.session.speed.label).font(.text(12.5, .medium)).monospacedDigit()
        }
        .menuStyle(.borderlessButton).frame(width: 64)
        .help(L10n.text("Playback speed"))
        .accessibilityLabel(L10n.text("Playback speed"))
        .accessibilityValue(player.session.speed.label)
    }

    private var selectedSpeed: Binding<PlaybackSpeed> {
        Binding(get: { player.session.speed }, set: { player.change(speed: $0) })
    }
}

private struct PlaybackPosition: View {
    @ObservedObject var clock: PlaybackClock
    let duration: Double
    let seek: (Double) -> Void
    @State private var dragged: Double?
    @State private var dragging = false

    private var shown: Double { min(dragged ?? clock.position, duration) }

    var body: some View {
        HStack(spacing: 10) {
            time(shown, alignment: .trailing)
            Slider(value: position, in: 0...max(duration, 1)) { editing in
                dragging = editing
                if !editing, let target = dragged {
                    seek(target)
                    dragged = nil
                }
            }
            .controlSize(.small).tint(Color.ink)
            .accessibilityLabel(L10n.text("Position in the recording"))
            .accessibilityValue(
                L10n.text("%@ of %@", WindowRules.duration(shown), WindowRules.duration(duration))
            )
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: seek(clock.position + ReadingSession.jump)
                case .decrement: seek(clock.position - ReadingSession.jump)
                @unknown default: break
                }
            }
            time(duration, alignment: .leading)
        }
    }

    private var position: Binding<Double> {
        Binding(get: { shown }, set: { move(to: $0) })
    }

    private func move(to position: Double) {
        if dragging {
            dragged = position
        } else {
            seek(position)
        }
    }

    private func time(_ seconds: Double, alignment: Alignment) -> some View {
        Text(WindowRules.duration(seconds)).font(.text(12)).monospacedDigit().foregroundStyle(Color.secondary)
            .frame(minWidth: 46, alignment: alignment).accessibilityHidden(true)
    }
}
