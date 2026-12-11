import AppKit
import SwiftUI
import TacitoCore

struct Sidebar: View {
    @ObservedObject var model: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage)
                    .resizable().frame(width: 26, height: 26)
                Text("Tácito").font(.text(15, .semibold)).foregroundStyle(Color.ink)
                Spacer()
            }
            .padding(.horizontal, 18).padding(.top, 46).padding(.bottom, 18)
            VStack(spacing: 2) {
                ForEach(MainSection.navigation, id: \.self) { section in item(section) }
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 12)
            RecordingCard(model: model).padding(.horizontal, 12).padding(.bottom, 10)
            VStack(spacing: 2) {
                ConnectRow(model: model)
                item(.settings)
            }
            .padding(.horizontal, 10)
            Rectangle().fill(Color.hairline).frame(height: 1).padding(.top, 8)
            user.padding(.horizontal, 18).padding(.vertical, 12)
        }
        .background(Color.sidebar)
    }

    private func item(_ section: MainSection) -> some View {
        let selected = model.section == section
        return Button {
            model.section = section
            if section == .meetings { model.opened = nil }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).font(.system(size: 13.5, weight: .regular))
                    .frame(width: 18)
                Text(section.title).font(.text(13.5, selected ? .medium : .regular))
                Spacer()
                if section == .settings && model.missingPermission {
                    Circle().fill(Color.pink).frame(width: 6, height: 6)
                }
                if section == .meetings, case .transcribing(let queued) = model.state {
                    Text("\(queued + 1)").font(.text(11, .medium)).monospacedDigit().foregroundStyle(Color.secondary)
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
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var user: some View {
        HStack(spacing: 9) {
            Text(People.initials(model.userName))
                .font(.text(11, .semibold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(Circle().fill(Color.ink))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.userName).font(.text(13, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(stateColor).frame(width: 6, height: 6)
                    Text(stateText).font(.text(11.5)).foregroundStyle(Color.secondary).lineLimit(1)
                }
            }
            Spacer()
            Button {
                model.quit()
            } label: {
                Image(systemName: "power").font(.system(size: 12)).foregroundStyle(Color.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L10n.text("Quit Tácito"))
        }
    }

    private var stateText: String {
        switch model.state {
        case .listening: return L10n.text("Listening")
        case .asking: return L10n.text("Meeting detected")
        case .recording: return L10n.text("Recording · %@", model.time)
        case .transcribing: return L10n.text("Transcribing")
        case .paused: return L10n.text("Paused")
        }
    }

    private var stateColor: Color {
        switch model.state {
        case .listening: return .green
        case .asking: return .orange
        case .recording: return .pink
        case .transcribing: return .blue
        case .paused: return .gray
        }
    }
}

struct RecordingCard: View {
    @ObservedObject var model: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.recording {
                HStack(spacing: 7) {
                    Bars(height: 11, width: 2).foregroundStyle(Color.pink)
                    Text(model.time).font(.text(13, .semibold)).monospacedDigit().foregroundStyle(Color.pinkText)
                    Spacer()
                }
                if !model.detail.isEmpty {
                    Text(model.detail).font(.text(12)).foregroundStyle(Color.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    pill(L10n.text("Notes"), "square.and.pencil", filled: false) { model.openNotes() }
                    pill(L10n.text("Stop"), "stop.fill", filled: true) { model.stop() }
                        .keyboardShortcut(".", modifiers: .command)
                }
                Button {
                    model.copyRecordingNotice()
                } label: {
                    Label(L10n.text("Copy recording notice"), systemImage: "bell")
                        .font(.text(11.5)).foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.text("Copies a short notice to paste in the meeting chat"))
            } else {
                HStack(spacing: 6) {
                    pill(L10n.text("New note"), "square.and.pencil", filled: false) {
                        model.hasNotes ? model.openNotes() : model.newNote()
                    }
                    pill(L10n.text("Record"), "record.circle", filled: true) { model.record() }
                        .disabled(!model.canRecord)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline))
    }

    private func pill(_ title: String, _ symbol: String, filled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.text(12.5, .medium)).lineLimit(1)
            }
            .foregroundStyle(filled ? Color.white : Color.ink)
            .frame(maxWidth: .infinity).frame(height: 30)
            .background(Capsule().fill(filled ? Color.ink : Color.chip))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
