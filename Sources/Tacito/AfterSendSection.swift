import SwiftUI
import TacitoCore

struct AfterSendSection: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let project = model.project { AfterProjectRow(state: project, choose: model.onProject) }
            if !model.meetingActions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: L10n.text("Share"))
                    ForEach(model.meetingActions, id: \.key) { action in row(action) }
                }
            }
        }
    }

    private func row(_ action: MeetingSendAction) -> some View {
        let send = model.meetingSends[action.plugin]
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(status(action, send)).font(.text(13)).foregroundStyle(
                    send?.state == .error ? Color.red : Color.ink
                )
                .fixedSize(horizontal: false, vertical: true)
                if send?.state == .sent, let detail = send?.detail {
                    Text(detail).font(.text(11.5)).foregroundStyle(Color.secondary).lineLimit(1).truncationMode(
                        .middle)
                }
            }
            Spacer(minLength: 8)
            if model.busyActions.contains(action.key) {
                Bars(height: 11, width: 2)
            } else if let label = button(send) {
                LinkText(text: label) { model.onSendMeeting(action) }
            }
        }
    }

    private func status(_ action: MeetingSendAction, _ send: MeetingSend?) -> String {
        if model.busyActions.contains(action.key) { return L10n.text("Sending to %@…", action.label) }
        switch send?.state {
        case nil: return L10n.text("Not sent to %@", action.label)
        case .pending?: return L10n.text("It will go to %@ when processing ends", action.label)
        case .sent?: return L10n.text("Sent to %@", action.label)
        case .error?: return L10n.text("Could not send to %@: %@", action.label, send?.error ?? "")
        }
    }

    private func button(_ send: MeetingSend?) -> String? {
        switch send?.state {
        case nil: return L10n.text("Send")
        case .pending?: return nil
        case .sent?: return L10n.text("Send again")
        case .error?: return L10n.text("Retry")
        }
    }
}
