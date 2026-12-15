import AppKit
import SwiftUI
import TacitoCore

struct AssistantPanel: View {
    @ObservedObject var model: AssistantModel
    @ObservedObject var main: MainModel
    @FocusState private var inputFocused: Bool

    private var meetingTitle: String? {
        main.section == .meetings && main.opened != nil ? main.meeting.header?.title : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.hairline).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if model.messages.isEmpty { welcome }
                        ForEach(model.messages) { message in
                            AssistantBubble(message: message, open: model.onOpenSource).id(message.id)
                        }
                        if model.thinking { thinking.id(-1) }
                        if let info = model.sessionInfo, !model.thinking { SessionNote(info: info) }
                    }
                    .padding(16)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { composer.padding(12).background(composerFade) }
                .onChange(of: model.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(model.messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: model.thinking) { _, thinking in
                    if thinking { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(-1, anchor: .bottom) } }
                }
            }
        }
        .background(Color.white)
    }

    private var composerFade: some View {
        LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0), location: 0),
                .init(color: Color.white.opacity(0.75), location: 0.45),
                .init(color: Color.white.opacity(0.92), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.text("Ask Tácito")).font(.text(14, .medium)).foregroundStyle(Color.ink)
            Spacer()
            Button {
                model.onNewChat()
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 13)).foregroundStyle(Color.secondary)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L10n.text("New chat")).disabled(model.messages.isEmpty)
            Button {
                main.assistantOpen = false
            } label: {
                Image(systemName: "sidebar.right").font(.system(size: 13)).foregroundStyle(Color.secondary)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L10n.text("Hide (⌘J)"))
        }
        .padding(.horizontal, 16).frame(height: 44)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Ready when you need me…")).font(.text(15, .medium)).foregroundStyle(Color.ink)
            Text(
                L10n.text(
                    "I answer from your meetings: transcripts, notes, summaries and open tasks. The text I need goes to the AI you chose in Settings."
                )
            )
            .font(.text(12.5)).foregroundStyle(Color.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(suggestions, id: \.self) { question in
                    Button {
                        model.input = question
                        model.submit()
                    } label: {
                        Text(question).font(.text(12.5)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hairline)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
    }

    private var suggestions: [String] {
        if meetingTitle != nil && model.scoped {
            return [
                L10n.text("What did we decide?"),
                L10n.text("What did I promise to do?"),
                L10n.text("Draft a short follow-up email"),
            ]
        }
        return [
            L10n.text("What did we agree in my last meeting?"),
            L10n.text("Which tasks are still open?"),
            L10n.text("What happened this week?"),
        ]
    }

    private var thinking: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L10n.text("Reading your meetings…")).font(.text(12.5)).foregroundStyle(Color.secondary)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = meetingTitle {
                Button {
                    model.scoped.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.scoped ? "scope" : "tray.full").font(.system(size: 10.5))
                        Text(model.scoped ? L10n.text("About: %@", title) : L10n.text("About: all meetings"))
                            .font(.text(11.5)).lineLimit(1)
                    }
                    .foregroundStyle(Color.secondary).padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(Color.chip))
                }
                .buttonStyle(.plain)
                .help(L10n.text("Switch between this meeting and all meetings"))
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L10n.text("Ask about your meetings…"), text: $model.input, axis: .vertical)
                    .textFieldStyle(.plain).font(.text(13.5)).lineLimit(1...6)
                    .frame(minHeight: 26)
                    .focused($inputFocused)
                    .onSubmit { model.submit() }
                Button {
                    model.submit()
                } label: {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(
                                model.input.trimmingCharacters(in: .whitespaces).isEmpty || model.thinking
                                    ? Color.ink.opacity(0.25) : Color.ink))
                }
                .buttonStyle(.plain)
                .disabled(model.input.trimmingCharacters(in: .whitespaces).isEmpty || model.thinking)
                .accessibilityLabel(L10n.text("Send"))
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.55)))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(inputFocused ? Color.ink.opacity(0.35) : Color.hairline))
        }
    }
}
