import SwiftUI
import TacitoCore

struct SettingsView: View {
    @ObservedObject var main: MainModel
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            navigation.frame(width: 220)
            Rectangle().fill(Color.hairline).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !model.error.isEmpty {
                        NoticeBanner(text: model.error) { model.error = "" }
                    }
                    page
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .background(Color.sidebar.opacity(0.45))
        }
        .onAppear {
            model.onLoad()
            main.loadPlugins()
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(MainSection.settings.title).font(.text(15, .semibold)).foregroundStyle(Color.ink)
                .padding(.horizontal, 10).padding(.top, 22).padding(.bottom, 12)
            ForEach(SettingsPage.allCases, id: \.self) { page in item(page) }
            Spacer()
        }
        .padding(.horizontal, 10)
    }

    private func item(_ page: SettingsPage) -> some View {
        let selected = model.page == page
        return Button {
            model.page = page
            model.opened = nil
        } label: {
            HStack(spacing: 10) {
                Image(systemName: page.symbol).font(.system(size: 13)).frame(width: 18)
                Text(page.title).font(.text(13.5, selected ? .medium : .regular)).lineLimit(1)
                Spacer()
                if page == .permissions && main.missingPermission {
                    Circle().fill(Color.pink).frame(width: 6, height: 6)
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

    @ViewBuilder private var page: some View {
        switch model.page {
        case .general: GeneralSettings(main: main, model: model)
        case .recording: RecordingSettings(main: main)
        case .transcription: TranscriptionSettings(main: main, model: model)
        case .ai: AISettings(model: model)
        case .plugins:
            if let name = model.opened {
                PluginDetail(main: main, model: model, name: name)
            } else {
                PluginGallery(main: main, model: model)
            }
        case .connect: ConnectSettings(main: main)
        case .permissions: PermissionsSettings(main: main)
        }
    }
}
