import SwiftUI
import TacitoCore

struct ConnectToolsGroup: View {
    var body: some View {
        SettingsGroup(
            title: L10n.text("What your AI can do with Tácito"),
            footer: L10n.text("Read only: it can never change, delete or record anything.")
        ) {
            row(
                "magnifyingglass", "search_meetings", L10n.text("Search meetings by person, topic or phrase"),
                divider: true)
            row("text.quote", "transcript", L10n.text("Read the transcript or the notes of a meeting"), divider: true)
            row("checklist", "open_tasks", L10n.text("See the open tasks, of everyone or of one person"), divider: true)
            row("person.crop.circle", "person", L10n.text("See a person's meetings and pending tasks"), divider: false)
        }
    }

    private func row(_ symbol: String, _ tool: String, _ text: String, divider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Color.ink).frame(
                    width: 28, height: 28
                )
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.chip))
                VStack(alignment: .leading, spacing: 2) {
                    Text(text).font(.text(13.5)).foregroundStyle(Color.ink)
                    Text(verbatim: tool).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if divider { Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 54) }
        }
    }
}

struct ConnectExamplesGroup: View {
    var body: some View {
        let examples = [
            L10n.text("What did I agree with Acme last week?"),
            L10n.text("Which tasks does Alice still owe me?"),
            L10n.text("Write the status update for my team from this week's meetings."),
            L10n.text("Prepare me for my 1:1 with Dan: what did we talk about last time?"),
        ]
        return SettingsGroup(title: L10n.text("Ask your AI things like")) {
            ForEach(Array(examples.enumerated()), id: \.offset) { index, example in
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "quote.opening").font(.system(size: 11)).foregroundStyle(Color.secondary)
                        Text(example).font(.text(13.5)).foregroundStyle(Color.ink).textSelection(.enabled)
                        Spacer()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    if index < examples.count - 1 {
                        Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 14)
                    }
                }
            }
        }
    }
}

struct ConnectPrivacyGroup: View {
    var body: some View {
        SettingsGroup(
            title: L10n.text("Privacy"),
            footer: L10n.text(
                "Tácito keeps a local note of which app connected, when and how many questions it asked, never what it asked."
            )
        ) {
            SettingsRow(
                title: L10n.text("It runs on this Mac"),
                subtitle: L10n.text("Your AI starts Tácito as a local process; there is no server on the internet.")
            ) { Image(systemName: "desktopcomputer").foregroundStyle(Color.secondary) }
            SettingsRow(
                title: L10n.text("What your AI reads goes to its provider"),
                subtitle: L10n.text("As in any chat: if Claude reads a transcript, Anthropic receives it."),
                divider: false
            ) { Image(systemName: "arrow.up.forward.app").foregroundStyle(Color.secondary) }
        }
    }
}
