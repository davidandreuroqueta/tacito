import Combine
import SwiftUI
import TacitoCore

struct ConnectAIButton: View {
    let clients: [AIClient]
    let action: () -> Void
    var animated = true
    @State private var index = 0
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tick = Timer.publish(every: 2.2, on: .main, in: .common).autoconnect()

    private var current: AIClient { clients[index % max(clients.count, 1)] }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(L10n.text("Connect your meetings to")).foregroundStyle(Color.white.opacity(0.78))
                HStack(spacing: 6) {
                    ClientIcon(client: current, size: 18)
                    Text(verbatim: displayName(current))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 9).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.14)))
                .id(current.id)
                .transition(
                    .asymmetric(
                        insertion: .offset(y: 14).combined(with: .opacity),
                        removal: .offset(y: -14).combined(with: .opacity)))
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .offset(x: hovering ? 2 : 0)
            }
            .font(.text(13.5, .semibold))
            .padding(.leading, 18).padding(.trailing, 14).frame(height: 42)
            .background(Capsule().fill(Color.ink))
            .overlay(Capsule(style: .circular).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .clipShape(Capsule())
            .shadow(color: Color.ink.opacity(hovering ? 0.28 : 0.16), radius: hovering ? 12 : 8, y: hovering ? 6 : 4)
            .scaleEffect(hovering ? 1.015 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering = inside } }
        .onReceive(tick) { _ in
            guard animated, !hovering, !reduceMotion, clients.count > 1 else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { index = (index + 1) % clients.count }
        }
        .accessibilityLabel(L10n.text("Connect your meetings to your AI"))
    }
}
