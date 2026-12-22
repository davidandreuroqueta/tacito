import SwiftUI
import TacitoCore

struct NoticeBanner: View {
    let text: String
    var dismiss: (() -> Void)?

    private static let tint = Color(nsColor: NSColor(hex: 0xB45309))
    private static let fill = Color(nsColor: NSColor(hex: 0xFFF7ED))
    private static let stroke = Color(nsColor: NSColor(hex: 0xFED7AA))

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13)).foregroundStyle(Self.tint)
                .padding(.top, 1)
            Text(text)
                .font(.text(12.5)).foregroundStyle(Color.ink)
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let dismiss {
                IconButton(symbol: "xmark", help: L10n.text("Dismiss the notice"), action: dismiss)
                    .padding(.top, -5)
            }
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Self.stroke))
    }
}
