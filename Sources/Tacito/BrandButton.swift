import SwiftUI

struct BrandButton: View {
    enum Style { case ink, secondary, plain }
    let text: String
    var symbol: String?
    var style: Style = .ink
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    Bars(color: style == .ink ? .white : .pink, height: 11, width: 2)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold))
                }
                Text(text).font(.text(13, .semibold)).lineLimit(1)
            }
            .foregroundStyle(style == .ink ? Color.white : Color.ink)
            .padding(.horizontal, 12).frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.button - 4, style: .continuous)
                    .fill(style == .ink ? Color.ink : (style == .secondary ? Color.white : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Brand.Radius.button - 4, style: .continuous)
                    .strokeBorder(style == .secondary ? Color.border : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!busy)
    }
}
