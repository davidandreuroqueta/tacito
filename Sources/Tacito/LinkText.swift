import SwiftUI

struct LinkText: View {
    let text: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.text(12.5, .semibold)).foregroundStyle(Color.ink).underline(color: .ink.opacity(0.3))
        }
        .buttonStyle(.plain)
    }
}
