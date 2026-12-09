import SwiftUI
import TacitoCore

struct Checkbox: View {
    let checked: Bool
    var help = L10n.text("Done")
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(checked ? Color.ink : Color.white)
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(checked ? Color.ink : Color.secondary.opacity(0.55), lineWidth: 1.3)
                if checked {
                    Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(Color.white)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(help)
        .accessibilityAddTraits(checked ? [.isSelected] : [])
    }
}
