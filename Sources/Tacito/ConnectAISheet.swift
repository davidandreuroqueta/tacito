import AppKit
import SwiftUI
import TacitoCore

struct ConnectAISheet: View {
    let clients: [AIClient]
    let done: () -> Void
    @State var selected = "claude-code"
    @State private var copied = false

    private var client: AIClient { clients.first { $0.id == selected } ?? clients[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Connect Tácito to your AI")).font(.text(19, .bold)).foregroundStyle(Color.ink)
                Text(
                    L10n.text(
                        "Tácito is an MCP server on this Mac. Your AI asks it about your meetings and cannot change anything."
                    )
                )
                .font(.text(12.5)).foregroundStyle(Color.secondary).fixedSize(horizontal: false, vertical: true)
            }
            chips
            step
            tools
            HStack(alignment: .top) {
                Text(L10n.text("What your AI reads goes to its provider, as in any chat."))
                    .font(.caption).foregroundStyle(Color.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button(L10n.text("Done"), action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 540)
        .background(Color.background)
        .environment(\.colorScheme, .light)
    }

    private var chips: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(clients) { chip in
                let isSelected = chip.id == selected
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selected = chip.id }
                    copied = false
                } label: {
                    HStack(spacing: 6) {
                        ClientIcon(client: chip, size: 18)
                        Text(verbatim: displayName(chip)).lineLimit(1)
                    }
                    .font(.text(12, .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.ink)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30)
                    .background(Capsule().fill(isSelected ? Color.ink : Color.white))
                    .overlay(
                        Capsule(style: .circular).strokeBorder(isSelected ? Color.clear : Color.border, lineWidth: 1)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var instruction: String {
        switch client.kind {
        case .command: return L10n.text("Run this once in Terminal:")
        case .config:
            if let file = client.location { return L10n.text("Add this to %@ and restart the app:", file) }
            return L10n.text("Most apps take an MCP server in this form (command and arguments):")
        }
    }

    private var step: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text(instruction).font(.text(12.5, .medium)).foregroundStyle(Color.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                copyButton
            }
            ScrollView(.vertical) {
                Text(verbatim: client.snippet)
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.ink)
                    .lineSpacing(2).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .frame(height: client.kind == .command ? 76 : 168)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.border))
        }
    }

    private var copyButton: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(client.snippet, forType: .string)
            withAnimation(.easeOut(duration: 0.15)) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { withAnimation { copied = false } }
        } label: {
            Label(
                copied ? L10n.text("Copied") : L10n.text("Copy"),
                systemImage: copied ? "checkmark" : "doc.on.doc"
            )
            .font(.text(12, .semibold)).foregroundStyle(Color.white)
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(Color.ink))
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
    }

    private var tools: some View {
        let described: [(String, String)] = [
            ("search_meetings", L10n.text("search meetings")),
            ("transcript", L10n.text("read a transcript")),
            ("open_tasks", L10n.text("see open tasks")),
            ("person", L10n.text("meetings with someone")),
        ]
        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("WHAT YOUR AI CAN DO")).font(.label).tracking(0.55).foregroundStyle(Color.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                ForEach(described, id: \.0) { tool, purpose in
                    HStack(spacing: 6) {
                        Text(verbatim: tool).font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.muted))
                        Text(purpose).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}
