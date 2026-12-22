import SwiftUI
import TacitoCore

struct MainView: View {
    @ObservedObject var model: MainModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
                .frame(width: 232)
            VStack(spacing: 0) {
                TopBar(model: model, searchFocused: $searchFocused)
                Rectangle().fill(Color.hairline).frame(height: 1)
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        if !model.error.isEmpty {
                            NoticeBanner(text: model.error) { model.dismissError() }
                                .padding(.horizontal, 28).padding(.top, 14)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if let notice = model.importNotice {
                            ImportBanner(notice: notice) { model.importNotice = nil }
                                .padding(.horizontal, 28).padding(.top, 14)
                                .transition(.opacity)
                        }
                        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .background(Color.white)
                    if model.assistantOpen {
                        Rectangle().fill(Color.hairline).frame(width: 1)
                        AssistantPanel(model: model.assistant, main: model)
                            .frame(width: 380)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: Brand.Radius.workspace, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Brand.Radius.workspace, style: .continuous)
                    .strokeBorder(Color.hairline)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 6, y: 1)
            .padding(.vertical, 10).padding(.trailing, 10)
        }
        .animation(.easeOut(duration: 0.18), value: model.error)
        .animation(.easeOut(duration: 0.18), value: model.importNotice)
        .animation(.easeOut(duration: 0.2), value: model.assistantOpen)
        .modifier(MeetingDrop(importMeetings: model.importMeetings))
        .frame(minWidth: 980, minHeight: 620)
        .background(Color.sidebar)
        .ignoresSafeArea()
        .environment(\.colorScheme, .light)
        .onChange(of: model.searchRequest) { _, _ in searchFocused = true }
    }

    @ViewBuilder private var content: some View {
        switch model.section {
        case .home:
            HomeView(model: model)
        case .meetings:
            if model.opened != nil {
                MeetingDetailView(model: model.meeting, main: model)
            } else {
                MeetingsPage(model: model)
            }
        case .people:
            Page(title: MainSection.people.title, subtitle: L10n.text("Voices and profiles stay on this Mac")) {
                PeopleView(model: model.people)
            }
        case .dictionary:
            DictionaryView(model: model.dictionary)
        case .connect:
            ConnectPage(model: model)
        case .settings:
            SettingsView(main: model, model: model.settings)
        }
    }
}

struct Page<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 26, weight: .medium)).foregroundStyle(Color.ink)
                    if let subtitle {
                        Text(subtitle).font(.text(13.5)).foregroundStyle(Color.secondary)
                    }
                }
                content()
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40).padding(.top, 34).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
    }
}
