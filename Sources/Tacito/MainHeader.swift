import AppKit
import SwiftUI
import TacitoCore

struct MainHeader: View {
    @ObservedObject var model: MainModel

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage).resizable().frame(
                width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("Tácito").font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    Circle().fill(stateColor).frame(width: 8, height: 8)
                    Text(stateText).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.tertiary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            actions
        }
    }

    @ViewBuilder private var actions: some View {
        if model.recording {
            Button {
                model.openNotes()
            } label: {
                Label(L10n.text("Notes"), systemImage: "square.and.pencil")
            }
            .controlSize(.large).help(L10n.text("Notes for this meeting (⌥⌘N)"))
            Button {
                model.stop()
            } label: {
                Label(L10n.text("Stop"), systemImage: "stop.fill").frame(minWidth: 80)
            }
            .controlSize(.large).keyboardShortcut(".", modifiers: .command)
        } else {
            Button {
                model.hasNotes ? model.openNotes() : model.newNote()
            } label: {
                Label(L10n.text("Note"), systemImage: "square.and.pencil")
            }
            .controlSize(.large).help(
                model.hasNotes
                    ? L10n.text("Show the open notes (⌥⌘N)") : L10n.text("New note without recording (⌥⌘N)"))
            Button {
                model.record()
            } label: {
                Label(L10n.text("Record now"), systemImage: "record.circle").frame(minWidth: 110)
            }
            .controlSize(.large).buttonStyle(.borderedProminent).tint(.red).disabled(!model.canRecord)
        }
    }

    private var subtitle: String {
        if !model.detail.isEmpty { return model.detail }
        return model.state == .listening ? L10n.text("I will ask you when a meeting starts") : ""
    }

    private var stateText: String {
        switch model.state {
        case .listening: return L10n.text("Listening")
        case .asking(let app): return L10n.text("Meeting detected in %@: record?", app)
        case .recording: return L10n.text("Recording · %@", model.time)
        case .transcribing(let queued):
            return queued > 0 ? L10n.text("Transcribing (%lld more in the queue)", queued) : L10n.text("Transcribing")
        case .paused(let until): return L10n.text("Detection paused until %@", until)
        }
    }

    private var stateColor: Color {
        switch model.state {
        case .listening: return .green
        case .asking: return .orange
        case .recording: return .red
        case .transcribing: return .blue
        case .paused: return .gray
        }
    }
}
