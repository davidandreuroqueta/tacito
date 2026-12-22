import SwiftUI
import TacitoCore

struct MeetingDetailView: View {
    @ObservedObject var model: MeetingDetailModel
    @ObservedObject var main: MainModel

    var body: some View {
        VStack(spacing: 0) {
            breadcrumb
            Rectangle().fill(Color.hairline).frame(height: 1)
            if let header = model.header {
                VStack(alignment: .leading, spacing: 0) {
                    head(header).frame(maxWidth: 820, alignment: .leading)
                        .padding(.horizontal, 40).padding(.top, 26)
                    tabs.frame(maxWidth: 820, alignment: .leading).padding(.horizontal, 40).padding(.top, 22)
                }
                .frame(maxWidth: .infinity)
                Rectangle().fill(Color.hairline).frame(height: 1)
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                PlayerBar(player: model.player, alwaysShown: model.tab == .transcript)
            }
        }
    }

    private var breadcrumb: some View {
        HStack(spacing: 8) {
            Button {
                main.opened = nil
            } label: {
                Text(MainSection.meetings.title).font(.text(13)).foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(
                Color.secondary)
            Text(model.header?.title ?? "").font(.text(13, .medium)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer()
            Menu {
                Button(L10n.text("Edit notes")) { model.onEditNotes() }
                if model.header?.hasVoices == true {
                    Button(L10n.text("Voices: listen and name who is speaking")) { model.onOpenVoices() }
                }
                if let header = model.header, header.processing.canStartAgain {
                    Button(L10n.text("Process again")) { model.onProcess(true) }.disabled(header.busy)
                }
                Button(L10n.text("Show in Finder")) { model.onOpenFolder() }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13)).foregroundStyle(Color.secondary)
                    .frame(width: 28, height: 24)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 24).frame(height: 44)
    }

    private func head(_ header: MeetingHeader) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(header.title).font(.system(size: 28, weight: .medium)).foregroundStyle(Color.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let start = header.start {
                    Chip {
                        Image(systemName: "calendar").font(.system(size: 11))
                        Text(
                            start.formatted(.dateTime.month(.abbreviated).day().year()) + " · "
                                + start.formatted(date: .omitted, time: .shortened))
                    }
                }
                if !header.participants.isEmpty {
                    Chip {
                        AvatarStack(names: header.participants, size: 16)
                        Text(L10n.text("%lld participants", header.participants.count))
                    }
                    .help(header.participants.joined(separator: ", "))
                }
                if let minutes = header.durationMin {
                    Chip {
                        Image(systemName: "clock").font(.system(size: 11))
                        Text(L10n.text("%lld min", minutes))
                    }
                }
                if let app = header.app, !app.isEmpty {
                    Chip {
                        Image(systemName: "video").font(.system(size: 11))
                        Text(app)
                    }
                }
            }
            HStack(spacing: 8) {
                action(L10n.text("Edit notes"), "square.and.pencil") { model.onEditNotes() }
                if header.hasVoices {
                    action(L10n.text("Voices"), "person.2.wave.2") { model.onOpenVoices() }
                }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11.5, weight: .medium))
                Text(title).font(.text(13, .medium))
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule(style: .circular).strokeBorder(Color.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var tabs: some View {
        HStack(spacing: 22) {
            ForEach(DetailTab.allCases, id: \.self) { tab in
                let selected = model.tab == tab
                Button {
                    model.tab = tab
                } label: {
                    VStack(spacing: 9) {
                        Text(tab.title).font(.text(13.5, selected ? .medium : .regular))
                            .foregroundStyle(selected ? Color.ink : Color.secondary)
                        Rectangle().fill(selected ? Color.ink : Color.clear).frame(height: 2)
                    }
                    .fixedSize().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer()
        }
    }

    @ViewBuilder private var content: some View {
        switch model.tab {
        case .notes: NotesTabView(model: model)
        case .summary: SummaryTabView(model: model, panel: model.panel)
        case .transcript: TranscriptTabView(model: model, panel: model.panel, player: model.player)
        }
    }
}
