import SwiftUI
import TacitoCore

struct FollowUpEmailSection: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.text("Follow-up email"), meta: model.email == nil ? nil : L10n.text("draft"))
            if let draft = model.email {
                self.draft(draft)
            } else {
                BrandButton(
                    text: model.busyActions.contains("email")
                        ? L10n.text("Writing in your voice…") : L10n.text("Write draft"),
                    symbol: "envelope", busy: model.busyActions.contains("email"), action: model.onWriteEmail)
                Text(L10n.text("The AI writes it in your voice from the summary. Nothing is sent."))
                    .font(.text(12)).foregroundStyle(Color.secondary).padding(.top, 8)
            }
        }
    }

    private func draft(_ draft: EmailDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            editor(draft)
            HStack(spacing: 7) {
                BrandButton(text: L10n.text("Open in Outlook"), symbol: "envelope", action: model.onOutlook)
                BrandButton(
                    text: model.copied ? L10n.text("Copied") : L10n.text("Copy"),
                    symbol: model.copied ? "checkmark" : "doc.on.doc",
                    style: .secondary, action: model.onCopy)
                BrandButton(
                    text: L10n.text("Regenerate"), style: .plain, busy: model.busyActions.contains("email"),
                    action: model.onWriteEmail)
            }
            .padding(.top, 10)
            Text(L10n.text("Written in your voice from the summary. Nothing is sent until you send it from Outlook."))
                .font(.text(12)).foregroundStyle(Color.secondary).padding(.top, 8).fixedSize(
                    horizontal: false, vertical: true)
        }
    }

    private func editor(_ draft: EmailDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            field(
                L10n.text("To"),
                draft.to.isEmpty ? L10n.text("no addresses: add them in Outlook") : draft.to.joined(separator: ", "))
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(L10n.text("Subject")).font(.text(12.5)).foregroundStyle(Color.secondary).frame(
                    width: 46, alignment: .leading)
                TextField(L10n.text("Subject"), text: text(\.subject))
                    .textFieldStyle(.plain).font(.text(12.5, .medium)).foregroundStyle(Color.ink)
            }
            Rectangle().fill(Color.border).frame(height: 1).padding(.top, 4)
            TextEditor(text: text(\.body))
                .font(.text(13.5)).foregroundStyle(Color.ink)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 220)
                .accessibilityLabel(L10n.text("Email text"))
        }
        .disabled(model.busyActions.contains("email"))
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).strokeBorder(Color.border))
    }

    private func text(_ part: WritableKeyPath<EmailDraft, String>) -> Binding<String> {
        Binding(get: { model.email?[keyPath: part] ?? "" }, set: { model.editEmail(part, $0) })
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.text(12.5)).foregroundStyle(Color.secondary).frame(width: 46, alignment: .leading)
            Text(value).font(.text(12.5, .medium)).foregroundStyle(Color.ink).lineLimit(2)
        }
    }
}
