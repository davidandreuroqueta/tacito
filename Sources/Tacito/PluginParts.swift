import AppKit
import SwiftUI
import TacitoCore

struct PluginTile: View {
    let display: PluginDisplay
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let path = display.icon, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                let rgb = PluginDisplay.rgb(display.tint)
                let tint = rgb.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? Color.secondary
                ZStack {
                    LinearGradient(
                        colors: [tint.opacity(0.95), tint.opacity(0.75)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                    Image(systemName: display.symbol ?? "puzzlepiece.extension.fill")
                        .font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color.black.opacity(0.06))
        )
        .accessibilityHidden(true)
    }
}

struct PluginBadge: View {
    let bundled: Bool

    var body: some View {
        Text(bundled ? L10n.text("From Tácito") : L10n.text("Custom"))
            .font(.text(10.5, .medium)).foregroundStyle(bundled ? Color.ink : Color.secondary)
            .padding(.horizontal, 7).frame(height: 18)
            .background(Capsule().fill(Color.chip))
    }
}

struct PluginStatusText: View {
    let entry: PluginEntry

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.text(12)).foregroundStyle(Color.secondary)
        }
    }

    private var text: String {
        guard let plugin = entry.installed else { return L10n.text("Not installed") }
        if plugin.lastError != nil && plugin.status == .enabled { return L10n.text("Active, with an error") }
        switch plugin.status {
        case .enabled: return L10n.text("Active")
        case .needsApproval: return L10n.text("Changed: approve again")
        case .disabled: return L10n.text("Installed, off")
        }
    }

    private var color: Color {
        guard let plugin = entry.installed else { return Color.secondary.opacity(0.4) }
        if plugin.lastError != nil && plugin.status == .enabled { return .orange }
        switch plugin.status {
        case .enabled: return .green
        case .needsApproval: return .pink
        case .disabled: return Color.secondary.opacity(0.6)
        }
    }
}
