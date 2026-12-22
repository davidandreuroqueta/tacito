import SwiftUI
import TacitoCore

struct ImportBanner: View {
    let notice: ImportNotice
    let dismiss: () -> Void

    var body: some View {
        switch notice.kind {
        case .problem: NoticeBanner(text: notice.text, dismiss: dismiss)
        case .working:
            row { ProgressView().controlSize(.small).accessibilityHidden(true) }
                .accessibilityElement(children: .combine)
        case .done:
            row {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(Color.ink)
                    .accessibilityHidden(true)
            }
        }
    }

    private func row<Mark: View>(@ViewBuilder mark: () -> Mark) -> some View {
        HStack(alignment: .center, spacing: 10) {
            mark().frame(width: 16)
            Text(notice.text).font(.text(12.5)).foregroundStyle(Color.ink)
                .lineLimit(PhoneImportReport.maxLines + 1).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if notice.kind == .done {
                IconButton(symbol: "xmark", help: L10n.text("Dismiss the notice"), action: dismiss)
            }
        }
        .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.chip))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline))
    }
}
