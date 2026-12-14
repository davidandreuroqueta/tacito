import SwiftUI
import TacitoCore

struct SessionNote: View {
    let info: AskSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if info.reset {
                Label(
                    L10n.text("I started a fresh conversation so the context does not keep growing."),
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(.text(11.5)).foregroundStyle(Color.secondary)
            }
            Text(
                L10n.text(
                    "Same conversation · %lld questions · %@ characters of context", info.turns,
                    UsageFormat.tokens(info.contextChars))
            )
            .font(.text(11.5)).foregroundStyle(Color.secondary)
            .help(L10n.text("Follow-up questions reuse the same session and only send what is new."))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
