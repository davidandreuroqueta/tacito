import SwiftUI
import TacitoCore

struct SearchField: View {
    let text: String
    @Binding var value: String
    var onSend: () -> Void = {}
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .medium)).foregroundStyle(
                Color.secondary)
            TextField(text, text: $value).textFieldStyle(.plain).font(.text(13.5)).foregroundStyle(Color.ink)
                .focused($focus).onSubmit(onSend)
            if !value.isEmpty {
                Button {
                    value = ""
                    onSend()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondary.opacity(0.6))
                }
                .buttonStyle(.plain).accessibilityLabel(L10n.text("Clear the search"))
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.button - 2, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: Brand.Radius.button - 2, style: .continuous)
                .strokeBorder(focus ? Color.ink : Color.border, lineWidth: focus ? 1.5 : 1))
    }
}
