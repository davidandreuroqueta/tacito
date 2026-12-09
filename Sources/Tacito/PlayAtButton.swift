import SwiftUI
import TacitoCore

struct PlayAtButton: View {
    let atSeconds: Double
    let key: String
    @ObservedObject var model: PanelModel

    private var playing: Bool { model.playing == key }

    var body: some View {
        Button {
            playing ? model.onStopPlayback() : model.onPlayAt(atSeconds, key)
        } label: {
            HStack(spacing: 5) {
                Text(WindowRules.duration(atSeconds)).font(.text(12, .medium)).monospacedDigit()
                if playing {
                    Bars(color: .white, height: 9, width: 2)
                } else {
                    Image(systemName: "play.fill").font(.system(size: 8))
                }
            }
            .foregroundStyle(playing ? Color.white : Color.secondary)
            .padding(.leading, 8).padding(.trailing, 7).frame(height: 22)
            .background(Capsule().fill(playing ? Color.ink : Color.muted))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(
            playing
                ? L10n.text("Stop")
                : L10n.text("Listen from %@", WindowRules.duration(After.audioStart(at: atSeconds)))
        )
        .accessibilityLabel(
            playing
                ? L10n.text("Playing. Press to stop")
                : L10n.text("Listen from minute %@", WindowRules.duration(atSeconds))
        )
    }
}
