import AppKit
import SwiftUI
import TacitoCore

struct PermissionRowView: View {
    let row: PermissionRow
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: row.symbol).frame(width: 20).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                Text(row.note ?? row.purpose).font(.caption)
                    .foregroundStyle(row.note == nil ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            state
            if row.state != .disabled && (row.state != .allowed || row.warning) {
                Button(L10n.text("Open Settings")) { NSWorkspace.shared.open(row.settings) }.controlSize(.small)
            }
        }
    }

    @ViewBuilder private var state: some View {
        switch row.state {
        case .allowed where row.warning:
            Label(L10n.text("Banners"), systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                .font(.caption).labelStyle(.titleAndIcon)
        case .allowed:
            Label(L10n.text("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
        case .denied:
            Label(L10n.text("Not allowed"), systemImage: "xmark.circle.fill").foregroundStyle(.red).font(.caption)
        case .undecided:
            Label(L10n.text("Pending"), systemImage: "questionmark.circle").foregroundStyle(.secondary).font(.caption)
        case .disabled:
            Text(L10n.text("Disabled")).foregroundStyle(.secondary).font(.caption)
        }
    }
}
