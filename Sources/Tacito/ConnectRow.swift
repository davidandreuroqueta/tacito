import SwiftUI
import TacitoCore

struct ConnectRow: View {
    @ObservedObject var model: MainModel

    private var connected: [AIConnection] { Connections.connected(model.connections?.clients ?? []) }

    var body: some View {
        let selected = model.section == .connect
        let clients = AIClients.all(python: model.pythonPath)
        Button {
            model.section = .connect
        } label: {
            HStack(spacing: 10) {
                Image(systemName: MainSection.connect.symbol).font(.system(size: 13)).frame(width: 18)
                Text(MainSection.connect.title).font(.text(13.5, selected ? .medium : .regular)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if connected.isEmpty {
                    Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1).frame(width: 7, height: 7)
                } else {
                    HStack(spacing: 6) {
                        HStack(spacing: -5) {
                            ForEach(connected.prefix(2)) { connection in
                                if let client = clients.first(where: { $0.id == connection.id }) {
                                    ClientIcon(client: client, size: 18)
                                        .background(Circle().fill(Color.white))
                                        .clipShape(Circle())
                                        .overlay(Circle().strokeBorder(Color.sidebar, lineWidth: 1.5))
                                }
                            }
                        }
                        if connected.contains(where: { Connections.active($0, now: Date()) }) {
                            Circle().fill(Color.green).frame(width: 7, height: 7)
                        }
                    }
                }
            }
            .foregroundStyle(selected ? Color.ink : Color.ink.opacity(0.78))
            .padding(.horizontal, 10).frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.selection : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onAppear { model.refreshConnections() }
    }

    private var help: String {
        guard let latest = connected.first else { return L10n.text("No AI has used your meetings yet") }
        let name = AIClients.all(python: model.pythonPath).first { $0.id == latest.id }?.name ?? latest.id
        return L10n.text("%@ used your meetings %@", name, RelativeTime.text(latest.lastSeenDate))
    }
}

enum RelativeTime {
    static func text(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.locale = Locale(identifier: L10n.language ?? Locale.preferredLanguages.first ?? "en")
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
