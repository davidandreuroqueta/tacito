import SwiftUI
import TacitoCore

struct TranscriptView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var searchFocused: Bool

    private var visible: [Segment] { LiveTranscript.filter(model.segments, speaker: model.speakerFilter) }

    var body: some View {
        let segments = visible
        let matches = LiveTranscript.matches(segments, query: model.transcriptQuery)
        let active = matches.isEmpty ? nil : matches[min(model.activeMatch, matches.count - 1)]
        return ScrollViewReader { proxy in
            VStack(spacing: 0) {
                bar(total: matches.count)
                Rectangle().fill(Color.border).frame(height: 1)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                            row(segment, active: active?.segment == index ? active?.range : nil).id(index)
                        }
                        if segments.isEmpty { empty }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
                }
                if model.state == .recording { isLive(proxy) }
            }
            .onChange(of: model.activeMatch) { _, _ in
                if let active {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(active.segment, anchor: .center) }
                }
            }
            .onChange(of: model.transcriptQuery) { _, _ in model.activeMatch = 0 }
            .onChange(of: model.segments.count) { _, _ in
                if model.transcriptQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
        }
        .background(Color.white)
    }

    private func bar(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(
                    Color.secondary)
                TextField(L10n.text("Search the transcript"), text: $model.transcriptQuery)
                    .textFieldStyle(.plain).font(.text(13.5)).foregroundStyle(Color.ink)
                    .focused($searchFocused)
                    .onSubmit { move(1, total) }
                    .accessibilityLabel(L10n.text("Search the transcript"))
                if !model.transcriptQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(LiveTranscript.count(active: model.activeMatch, total: total)).font(.text(12))
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary).lineLimit(1)
                    arrow("chevron.up", L10n.text("Previous")) { move(-1, total) }
                    arrow("chevron.down", L10n.text("Next")) { move(1, total) }
                }
            }
            .padding(.leading, 10).padding(.trailing, 6).frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).fill(
                    searchFocused ? Color.white : Color.muted)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous)
                    .strokeBorder(searchFocused ? Color.ink : Color.clear, lineWidth: 1.5))
            HStack(spacing: 6) {
                ForEach(SpeakerFilter.allCases, id: \.self) { filter in profile(filter) }
            }
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
    }

    private func move(_ step: Int, _ total: Int) {
        guard total > 0 else { return }
        model.activeMatch = (min(model.activeMatch, total - 1) + step + total) % total
    }

    private func arrow(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondary)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private func profile(_ filter: SpeakerFilter) -> some View {
        let selected = model.speakerFilter == filter
        return Button {
            model.speakerFilter = filter
            model.activeMatch = 0
        } label: {
            Text(filter.title).font(.text(12, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(selected ? Color.ink : Color.clear))
                .overlay(Capsule(style: .circular).strokeBorder(selected ? Color.clear : Color.border))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func row(_ segment: Segment, active: Range<String.Index>?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(WindowRules.duration(segment.start)).font(.text(12, .medium)).monospacedDigit().foregroundStyle(
                Color.secondary
            )
            .frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if segment.isMe { Capsule().fill(Color.pink).frame(width: 12, height: 3) }
                    Text(segment.isMe ? L10n.text("ME") : L10n.text("OTHERS")).font(.text(12, .semibold)).tracking(0.6)
                        .foregroundStyle(segment.isMe ? Color.ink : Color.secondary)
                }
                Text(highlighted(segment.text, active: active)).font(.text(13.5)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }
        .padding(.vertical, 7)
    }

    private func highlighted(_ text: String, active: Range<String.Index>?) -> AttributedString {
        var attributed = AttributedString(text)
        for range in LiveTranscript.ranges(of: model.transcriptQuery, in: text) {
            guard let attributedRange = Range(range, in: attributed) else { continue }
            attributed[attributedRange][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] =
                range == active ? Color.pink.opacity(0.42) : Color.pink.opacity(0.16)
        }
        return attributed
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Bars(color: .secondary.opacity(0.5), height: 26, width: 6, animate: false)
            Text(L10n.text("No transcript yet")).font(.text(15, .semibold)).foregroundStyle(Color.ink).padding(.top, 8)
            Text(L10n.text("Catches up every minute while you record, on this Mac."))
                .font(.text(13)).foregroundStyle(Color.secondary).multilineTextAlignment(.center).frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }

    private func isLive(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Bars(height: 10, width: 2)
            Text(
                L10n.text(
                    "Live · %@ behind",
                    WindowRules.duration(
                        Double(LiveTranscript.delay(seconds: model.seconds, coveredUntil: model.coveredUntil)))
                )
            )
            .font(.text(12)).monospacedDigit().foregroundStyle(Color.secondary)
            Spacer(minLength: 0)
            LinkText(text: L10n.text("Jump to the end")) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Color.border).frame(height: 1) }
    }
}
