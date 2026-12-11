import SwiftUI
import TacitoCore

struct TranscriptTabView: View {
    @ObservedObject var model: MeetingDetailModel
    @ObservedObject var panel: PanelModel

    var body: some View {
        let turns = MeetingTranscript.matching(model.turns, query: model.transcriptQuery)
        VStack(spacing: 0) {
            if !model.turns.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.secondary)
                    TextField(L10n.text("Search the transcript"), text: $model.transcriptQuery)
                        .textFieldStyle(.plain).font(.text(13.5))
                    if !model.transcriptQuery.isEmpty {
                        Text(L10n.text("%lld turns", turns.count)).font(.text(12)).foregroundStyle(Color.secondary)
                    }
                }
                .padding(.horizontal, 12).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.chip))
                .frame(maxWidth: 820).padding(.horizontal, 40).padding(.top, 16).padding(.bottom, 4)
            }
            if let error = panel.afterError {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    Text(error).font(.text(12.5)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.brandError)
                .frame(maxWidth: 820, alignment: .leading).padding(.horizontal, 40).padding(.top, 8)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(turns) { turn in row(turn) }
                    if model.turns.isEmpty {
                        EmptyState(
                            symbol: "waveform", title: L10n.text("No transcript yet"),
                            text: L10n.text("It appears here when the meeting is transcribed, on this Mac."),
                            button: nil, action: {})
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, 40).padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ turn: Turn) -> some View {
        let playing = panel.playing == "turn-\(turn.index)"
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Circle().fill(Color.speaker(MeetingTranscript.colorIndex(of: turn.speaker, isMe: turn.isMe)))
                    .frame(width: 10, height: 10)
                Text(turn.speaker).font(.text(13, .medium)).foregroundStyle(Color.ink)
                Button {
                    model.onPlay(turn)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: playing ? "stop.fill" : "play.fill").font(.system(size: 8))
                        Text(WindowRules.duration(turn.start)).font(.text(12)).monospacedDigit()
                    }
                    .foregroundStyle(playing ? Color.white : Color.secondary)
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(Capsule().fill(playing ? Color.ink : Color.chip))
                }
                .buttonStyle(.plain)
                .help(L10n.text("Listen from here"))
            }
            Text(turn.text).font(.text(14.5)).foregroundStyle(Color.ink).lineSpacing(2)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}
