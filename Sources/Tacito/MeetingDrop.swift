import SwiftUI
import TacitoCore

struct MeetingDrop: ViewModifier {
    let importMeetings: ([URL]) -> Void
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay { if targeted { invitation.transition(.opacity) } }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: targeted)
            .dropDestination(for: URL.self) { dropped, _ in
                let files = dropped.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                importMeetings(files)
                return true
            } isTargeted: {
                targeted = $0
            }
    }

    private var invitation: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 26, weight: .light))
            Text(L10n.text("Drop the meeting here to import it")).font(.text(15, .medium))
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.94))
        .overlay(
            RoundedRectangle(cornerRadius: Brand.Radius.workspace, style: .continuous)
                .strokeBorder(Color.ink, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).padding(14)
        )
        .allowsHitTesting(false)
    }
}
