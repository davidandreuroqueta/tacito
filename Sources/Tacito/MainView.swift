import SwiftUI
import TacitoCore

struct MainView: View {
    @ObservedObject var model: MainModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
                .frame(width: 232)
            Rectangle().fill(Color.hairline).frame(width: 1)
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
        }
        .animation(.easeOut(duration: 0.18), value: model.error)
        .animation(.easeOut(duration: 0.2), value: model.assistantOpen)
        .frame(minWidth: 980, minHeight: 620)
        .background(Color.white)
        .environment(\.colorScheme, .light)
        .background(shortcuts)
    }

    private var shortcuts: some View {
        Group {
            Button("") { searchFocused = true }.keyboardShortcut("k", modifiers: .command)
            Button("") { model.assistantOpen.toggle() }.keyboardShortcut("j", modifiers: .command)
            ForEach(Array(MainSection.allCases.enumerated()), id: \.offset) { index, section in
                Button("") { model.section = section }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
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
        case .settings:
            SettingsForm(model: model).frame(maxWidth: 760).frame(maxWidth: .infinity)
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
