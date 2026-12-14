import SwiftUI
import TacitoCore

struct LiveView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var fieldFocused: Bool

    private func icon(_ mode: LiveMode) -> String {
        switch mode {
        case .summary: return "list.bullet"
        case .minute, .five: return "clock"
        case .questions: return "questionmark.bubble"
        case .free: return "text.bubble"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let mention = model.mention { MentionCard(model: model, mention: mention) }
                    if let panel = model.livePanel, !panel.isEmpty { PanelSection(model: model, panel: panel) }
                    let liveCards = model.cards.filter { $0.event == "live.segments" }
                    if !liveCards.isEmpty { CardRow(cards: liveCards, model: model) }
                    if model.canAsk { hotkeys }
                    if let query = model.thinking {
                        LiveThinkingCard(mode: query.mode, question: query.question, seconds: model.seconds)
                    }
                    if let notice = model.liveError { LiveErrorCard(notice: notice) }
                    ForEach(model.answers, id: \.self) { answer in LiveAnswerCard(model: model, answer: answer) }
                    if model.answers.isEmpty && model.thinking == nil && model.liveError == nil && !model.hasPassiveLive
                    {
                        empty
                    }
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
            }
            if model.canAsk { questionField }
        }
        .background(Color.white)
    }

    private var hotkeys: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
            ForEach(LiveMode.shortcuts, id: \.self) { mode in hotkey(mode) }
        }
    }

    private func hotkey(_ mode: LiveMode) -> some View {
        let busy = model.thinking?.mode == mode
        return Button {
            model.onQuery(mode, nil)
        } label: {
            HStack(spacing: 8) {
                if busy {
                    Bars(color: .pink, height: 13, width: 2.5)
                } else {
                    Image(systemName: icon(mode)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(
                        Color.secondary)
                }
                Text(mode.title).font(.text(13, .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(busy ? Color.white : Color.ink)
            .padding(.horizontal, 11).frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous)
                    .fill(busy ? Color.ink : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous)
                    .strokeBorder(busy ? Color.clear : Color.border)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(model.thinking == nil)
        .opacity(model.thinking != nil && !busy ? 0.45 : 1)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Bars(color: .secondary.opacity(0.5), height: 26, width: 6, animate: false)
            Text(model.canAsk ? L10n.text("Ask whenever you need") : L10n.text("No answers"))
                .font(.text(15, .semibold)).foregroundStyle(Color.ink).padding(.top, 8)
            Text(L10n.text("Answers come from what was said up to that moment. Nothing appears on its own."))
                .font(.text(13)).foregroundStyle(Color.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }

    private var questionField: some View {
        let send = {
            let question = model.question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty, model.thinking == nil else { return }
            model.onQuery(.free, question)
            model.question = ""
        }
        return HStack(spacing: 8) {
            TextField(L10n.text("Ask about what was said so far…"), text: $model.question)
                .textFieldStyle(.plain).font(.text(13.5)).foregroundStyle(Color.ink)
                .focused($fieldFocused)
                .onSubmit(send)
                .accessibilityLabel(L10n.text("Free question"))
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.white)
                    .frame(width: 30, height: 30).background(Circle().fill(Color.ink))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("Ask"))
            .opacity(model.question.trimmingCharacters(in: .whitespaces).isEmpty ? 0.35 : 1)
        }
        .padding(.leading, 14).padding(.trailing, 5).frame(height: 40)
        .background(Capsule().fill(Color.white))
        .overlay(
            Capsule(style: .circular).strokeBorder(
                fieldFocused ? Color.ink : Color.border, lineWidth: fieldFocused ? 1.5 : 1)
        )
        .shadow(color: Color.ink.opacity(0.07), radius: 7, y: 4)
        .disabled(model.thinking != nil)
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
        .background(Color.white)
    }
}
