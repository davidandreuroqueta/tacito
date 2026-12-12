import SwiftUI
import TacitoCore

struct ConnectPage: View {
    @ObservedObject var model: MainModel
    @State private var sheet: String?

    private var clients: [AIClient] { AIClients.all(python: model.pythonPath) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                SettingsHeading(
                    title: MainSection.connect.title,
                    subtitle: L10n.text(
                        "Tácito is also an MCP server on this Mac. Connect Claude, Codex, Cursor, Gemini and others, and ask them about your meetings from wherever you work."
                    ))
                ConnectAIButton(clients: clients) { sheet = "claude-code" }
                    .frame(maxWidth: .infinity)
                if let latest = Connections.connected(model.connections?.clients ?? []).first {
                    latestBanner(latest)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("Your AI tools")).font(.text(13, .medium)).foregroundStyle(Color.secondary)
                        .padding(.leading, 4)
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12
                    ) {
                        ForEach(clients.filter { $0.id != "other" }) { client in
                            ConnectionCard(client: client, connection: connection(client.id)) { sheet = client.id }
                        }
                    }
                }
                if let unknown = model.connections?.unknown, !unknown.isEmpty { others(unknown) }
                ConnectToolsGroup()
                ConnectExamplesGroup()
                ConnectPrivacyGroup()
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40).padding(.top, 34).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .task {
            while !Task.isCancelled {
                model.refreshConnections()
                try? await Task.sleep(for: .seconds(Connections.refreshInterval))
            }
        }
        .sheet(item: Binding(get: { sheet.map(SheetID.init) }, set: { sheet = $0?.id })) { item in
            ConnectAISheet(clients: clients, done: { sheet = nil }, selected: item.id)
        }
    }

    private struct SheetID: Identifiable {
        let id: String
    }

    private func connection(_ id: String) -> AIConnection? { model.connections?.clients.first { $0.id == id } }

    private func latestBanner(_ latest: AIConnection) -> some View {
        let name = clients.first { $0.id == latest.id }?.name ?? latest.id
        return HStack(spacing: 12) {
            if let client = clients.first(where: { $0.id == latest.id }) { ClientIcon(client: client, size: 30) }
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text("%@ used your meetings %@", name, RelativeTime.text(latest.lastSeenDate)))
                    .font(.text(13.5, .medium)).foregroundStyle(Color.ink)
                Text(L10n.text("%lld sessions · %lld questions to Tácito", latest.sessions, latest.calls))
                    .font(.text(12)).foregroundStyle(Color.secondary)
            }
            Spacer()
            Circle().fill(Connections.active(latest, now: Date()) ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline))
    }

    private func others(_ unknown: [AIConnection]) -> some View {
        SettingsGroup(title: L10n.text("Other apps that connected")) {
            ForEach(Array(unknown.enumerated()), id: \.element.id) { index, item in
                SettingsRow(
                    title: item.name ?? item.id,
                    subtitle: L10n.text("%lld questions · last %@", item.calls, RelativeTime.text(item.lastSeenDate)),
                    divider: index < unknown.count - 1
                ) { EmptyView() }
            }
        }
    }
}

struct ConnectionCard: View {
    let client: AIClient
    let connection: AIConnection?
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ClientIcon(client: client, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(client.name).font(.text(14, .medium)).foregroundStyle(Color.ink)
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 7, height: 7)
                        Text(status).font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
                Spacer()
            }
            Spacer(minLength: 0)
            HStack {
                if let connection, connection.connected {
                    Text(L10n.text("%lld sessions · %lld questions", connection.sessions, connection.calls))
                        .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                }
                Spacer()
                PillButton(
                    title: state == .notConfigured || state == .unknown ? L10n.text("Connect") : L10n.text("How to"),
                    symbol: state == .notConfigured || state == .unknown ? "link" : "doc.text",
                    filled: state == .notConfigured, action: open)
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 124, maxHeight: 124, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
    }

    private var state: AIConnection.State { connection?.state ?? .unknown }

    private var status: String {
        switch state {
        case .connected:
            return L10n.text("Connected · last used %@", RelativeTime.text(connection?.lastSeenDate))
        case .configured: return L10n.text("Set up, not used yet")
        case .notConfigured: return L10n.text("Not connected")
        case .unknown: return L10n.text("I cannot tell if it is set up")
        }
    }

    private var color: Color {
        switch state {
        case .connected: return .green
        case .configured: return .orange
        case .notConfigured, .unknown: return Color.secondary.opacity(0.4)
        }
    }
}
