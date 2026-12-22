import SwiftUI
import TacitoCore

struct SettingsHeading: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 24, weight: .medium)).foregroundStyle(Color.ink)
            if let subtitle {
                Text(subtitle).font(.text(13.5)).foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.text(13, .medium)).foregroundStyle(Color.secondary).padding(.leading, 4) }
            VStack(spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline))
            if let footer {
                Text(footer).font(.text(12)).foregroundStyle(Color.secondary).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var divider = true
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.text(13.5)).foregroundStyle(Color.ink)
                    if let subtitle {
                        Text(subtitle).font(.text(12)).foregroundStyle(Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                trailing()
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            if divider { Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 14) }
        }
    }
}

struct SettingsToggle: View {
    let title: String
    var subtitle: String?
    var divider = true
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, divider: divider) {
            Toggle("", isOn: Binding(get: { isOn }, set: set)).labelsHidden().toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

struct CommitField: View {
    let placeholder: String
    let value: String
    var width: CGFloat = 240
    var secure = false
    let commit: (String) -> Void
    @State private var edit = FieldEdit()
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $edit.text)
            } else {
                TextField(placeholder, text: $edit.text)
            }
        }
        .textFieldStyle(.plain).font(.text(13)).focused($focused)
        .padding(.horizontal, 9).frame(width: width, height: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.chip))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(focused ? Color.ink.opacity(0.3) : Color.clear)
        )
        .onSubmit { save(edit.submit(over: value)) }
        .onReceive(NotificationCenter.default.publisher(for: .saveFields)) { _ in save(edit.submit(over: value)) }
        .onChange(of: focused) { _, now in if !now { save(edit.leave()) } }
        .onAppear { edit = FieldEdit(value, keepsSpaces: secure) }
        .onChange(of: value) { _, now in edit.show(now) }
    }

    private func save(_ typed: String?) {
        guard let typed else { return }
        commit(typed)
        if secure { edit.clear() }
    }
}

extension Notification.Name {
    static let saveFields = Notification.Name("tacito.saveFields")
}

struct PillButton: View {
    let title: String
    var symbol: String?
    var filled = false
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.mini)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.text(12.5, .medium)).lineLimit(1)
            }
            .foregroundStyle(filled ? Color.white : Color.ink)
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(filled ? Color.ink : Color.white))
            .overlay(Capsule(style: .circular).strokeBorder(filled ? Color.clear : Color.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(busy)
    }
}
