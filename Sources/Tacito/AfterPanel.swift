import SwiftUI
import TacitoCore

struct StructuredAfter: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                jumps(proxy)
                Rectangle().fill(Color.border).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let message = model.afterError { afterError(message) }
                        AfterSendSection(model: model)
                        if let summary = model.meetingSummary {
                            AfterSummarySection(model: model, summary: summary).id(AfterJump.summary)
                            let processed = model.cards.filter {
                                $0.event == "meeting.processed" || $0.event == "meeting.send"
                            }
                            if !processed.isEmpty { CardRow(cards: processed, model: model) }
                            AfterTasksSection(model: model, summary: summary).id(AfterJump.tasks)
                        }
                        FollowUpEmailSection(model: model).id(AfterJump.email)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 18)
                }
            }
            .onAppear { if let jump = model.jump { proxy.scrollTo(jump, anchor: .top) } }
            .onChange(of: model.jump) { _, jump in
                if let jump { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(jump, anchor: .top) } }
            }
        }
        .background(Color.white)
    }

    private func jumps(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            ForEach(AfterJump.allCases, id: \.self) { jump in
                let selected = (model.jump ?? .summary) == jump
                Button {
                    model.jump = jump
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(jump, anchor: .top) }
                } label: {
                    Text(
                        jump == .tasks && (model.meetingSummary?.openCount ?? 0) > 0
                            ? L10n.text("Tasks %lld", model.meetingSummary?.openCount ?? 0) : jump.title
                    )
                    .font(.text(12, selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(selected ? Color.ink : Color.clear))
                    .overlay(Capsule(style: .circular).strokeBorder(selected ? Color.clear : Color.border))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            if let template = model.meetingSummary?.template {
                Text(L10n.text("Template: %@", templateName(template))).font(.text(12)).foregroundStyle(
                    Color.secondary
                )
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
    }

    private func templateName(_ template: String) -> String {
        switch template {
        case "client": return L10n.text("Client")
        case "internal": return L10n.text("Internal")
        case "one-on-one": return "1:1"
        case "committee": return L10n.text("Committee")
        default: return template
        }
    }

    private func afterError(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Color.brandError)
            Text(message).font(.text(12.5)).foregroundStyle(Color.brandError).fixedSize(
                horizontal: false, vertical: true
            )
            .textSelection(.enabled)
        }
    }
}
