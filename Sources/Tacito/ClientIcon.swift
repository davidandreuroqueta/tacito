import AppKit
import SwiftUI
import TacitoCore

struct ClientIcon: View {
    let client: AIClient
    let size: CGFloat

    var body: some View {
        if let url = AIClients.logo(client.id), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .padding(size * 0.14)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Color.white))
                .accessibilityHidden(true)
        } else {
            Image(systemName: client.symbol).font(.system(size: size * 0.62, weight: .semibold))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

func displayName(_ client: AIClient) -> String { client.id == "other" ? L10n.text("another AI") : client.name }
