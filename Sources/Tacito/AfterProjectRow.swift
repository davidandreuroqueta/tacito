import SwiftUI
import TacitoCore

struct AfterProjectRow: View {
    let state: ProjectState
    let choose: (ProjectChoice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: L10n.text("Project"))
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Menu {
                    ForEach(Array(state.choices.enumerated()), id: \.offset) { _, choice in
                        if choice == .none { Divider() }
                        Button {
                            choose(choice)
                        } label: {
                            if state.isSelected(choice) {
                                Label(ProjectState.label(choice), systemImage: "checkmark")
                            } else {
                                Text(ProjectState.label(choice))
                            }
                        }
                    }
                } label: {
                    Text(state.title).font(.text(13)).foregroundStyle(
                        state.decision == nil ? Color.secondary : Color.ink)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                if let status = state.status {
                    Text(status).font(.text(11.5)).foregroundStyle(Color.secondary).lineLimit(1)
                }
            }
        }
    }
}
