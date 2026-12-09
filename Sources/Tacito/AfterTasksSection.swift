import SwiftUI
import TacitoCore

struct AfterTasksSection: View {
    @ObservedObject var model: PanelModel
    let summary: MeetingSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(
                title: L10n.text("Tasks"),
                meta: summary.tasks.isEmpty ? L10n.text("none") : L10n.text("%lld open", summary.openCount)
            ) {
                ForEach(model.taskActions, id: \.key) { action in
                    let ids = summary.pendingIds(for: action.plugin)
                    if !ids.isEmpty {
                        if model.busyActions.contains(action.key) {
                            Bars(height: 11, width: 2)
                        } else {
                            LinkText(text: L10n.text("All to %@", action.label)) { model.onSendTasks(action, ids) }
                        }
                    }
                }
            }
            ForEach(summary.tasks) { task in row(task) }
        }
    }

    private func row(_ task: MeetingTask) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Checkbox(checked: task.done, help: L10n.text("Task done")) { model.onMarkTask(task.id, !task.done) }
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                .opacity(model.busyActions.contains("task-\(task.id)") ? 0.4 : 1)
                .allowsHitTesting(!model.busyActions.contains("task-\(task.id)"))
            VStack(alignment: .leading, spacing: 3) {
                Text(task.text).font(.text(13.5)).foregroundStyle(task.done ? Color.secondary : Color.ink)
                    .strikethrough(task.done, color: .secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(
                        [task.owner ?? L10n.text("No owner"), After.taskDate(task.due) ?? L10n.text("no date")].joined(
                            separator: " · ")
                    )
                    .font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1)
                    if let atSeconds = task.atSeconds {
                        PlayAtButton(atSeconds: atSeconds, key: "t\(task.id)", model: model)
                    }
                    Spacer(minLength: 0)
                    links(task)
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func links(_ task: MeetingTask) -> some View {
        ForEach(task.links.keys.sorted(), id: \.self) { plugin in
            if let taskLink = task.links[plugin] {
                if let url = taskLink.link {
                    LinkText(text: taskLink.ref) { model.onOpenURL(url) }
                } else {
                    Text(taskLink.ref).font(.text(12, .semibold)).foregroundStyle(Color.secondary)
                }
            }
        }
        if !task.done {
            ForEach(model.taskActions.filter { task.links[$0.plugin] == nil }, id: \.key) { action in
                if model.busyActions.contains("\(action.key)-\(task.id)") || model.busyActions.contains(action.key) {
                    Bars(height: 11, width: 2)
                } else {
                    LinkText(text: L10n.text("To %@", action.label)) { model.onSendTasks(action, [task.id]) }
                }
            }
        }
    }
}
