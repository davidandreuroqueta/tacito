import SwiftUI
import TacitoCore

struct TranscriptTabView: View {
    @ObservedObject var model: MeetingDetailModel
    @ObservedObject var panel: PanelModel
    @ObservedObject var player: MeetingPlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let readingLine = UnitPoint(x: 0.5, y: 0.25)

    private var shown: [Turn] { MeetingTranscript.matching(model.turns, query: model.transcriptQuery) }

    var body: some View {
        let turns = shown
        VStack(spacing: 0) {
            if !model.turns.isEmpty { search(found: turns.count) }
            if let error = panel.afterError { problem(error) }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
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
                .overlay(alignment: .bottom) { if player.session.offersToFollow { backToPlaying } }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: player.session.offersToFollow)
                .onAppear { reveal(with: proxy, animated: false) }
                .onChange(of: player.session.reveals) { reveal(with: proxy, animated: !reduceMotion) }
            }
        }
    }

    private func row(_ turn: Turn) -> some View {
        let current = player.session.turn == turn.index
        return TranscriptRow(
            turn: turn, playing: current && player.session.playing, current: current,
            playable: player.session.available, play: { player.play(turn) }, pause: { player.pause() },
            onScroll: { player.scrolled(turnVisible: $0) })
    }

    private func reveal(with proxy: ScrollViewProxy, animated: Bool) {
        guard let focus = player.session.focus else { return }
        withAnimation(animated ? .easeInOut(duration: 0.35) : nil) {
            proxy.scrollTo(focus, anchor: Self.readingLine)
        }
    }

    private var backToPlaying: some View {
        Button {
            if !shown.contains(where: { $0.index == player.session.turn }) { model.transcriptQuery = "" }
            player.follow()
        } label: {
            Label(L10n.text("Back to what is playing"), systemImage: "text.line.first.and.arrowtriangle.forward")
                .font(.text(12.5, .medium)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(Color.ink))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).padding(.bottom, 14)
        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
        .transition(.opacity)
    }

    private func search(found: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.secondary)
            TextField(L10n.text("Search the transcript"), text: $model.transcriptQuery)
                .textFieldStyle(.plain).font(.text(13.5))
            if !model.transcriptQuery.isEmpty {
                Text(L10n.text("%lld turns", found)).font(.text(12)).foregroundStyle(Color.secondary)
            }
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.chip))
        .frame(maxWidth: 820).padding(.horizontal, 40).padding(.top, 16).padding(.bottom, 4)
    }

    private func problem(_ error: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
            Text(error).font(.text(12.5)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.brandError)
        .frame(maxWidth: 820, alignment: .leading).padding(.horizontal, 40).padding(.top, 8)
    }
}
