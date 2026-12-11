import Foundation
import ServiceManagement
import TacitoCore

@MainActor
struct MainModelUpdater {
    let context: AppContext
    let recording: RecordingCoordinator
    let permissions: PermissionsModel

    func update(_ model: MainModel) {
        let recorder = context.recorder
        set(model, \.state, state())
        var detail = recorder.recording ? recording.currentTitle : ""
        if recorder.recording, let remaining = context.countdown {
            detail = L10n.text("The meeting seems to be over · stopping in %lld s", Int(remaining.rounded(.up)))
        }
        set(model, \.detail, detail)
        set(model, \.time, WindowRules.duration(recorder.seconds))
        set(model, \.canRecord, recording.canRecord)
        set(model, \.permissions, permissions.rows())
        set(model, \.openAtLogin, SMAppService.mainApp.status == .enabled)
        set(model, \.loginAvailable, Prompts.inApp)
        set(model, \.error, context.lastError)
        set(model, \.recent, context.recent)
        set(model, \.withScreen, Preferences.withScreen)
        set(model, \.openNotesOnRecord, Preferences.openNotes)
        set(model, \.hasNotes, context.notebook.folder != nil)
        set(model, \.backgroundTranscription, context.backgroundTranscription)
        set(model, \.showLiveTranscript, Preferences.showLiveTranscript)
        set(model, \.recordingsFolder, context.config.expandedMeetingsDir)
        set(model, \.pythonPath, context.config.python)
        set(model, \.userName, context.config.me)
    }

    private func set<Value: Equatable>(
        _ model: MainModel, _ property: ReferenceWritableKeyPath<MainModel, Value>, _ value: Value
    ) {
        if model[keyPath: property] != value { model[keyPath: property] = value }
    }

    private func state() -> AppState {
        if context.recorder.recording { return .recording }
        if context.machine.phase == .asking { return .asking(context.machine.app ?? "?") }
        if context.pipeline.busy { return .transcribing(context.pipeline.pendingCount) }
        if let until = context.pausedUntil { return .paused(until.formatted(date: .omitted, time: .shortened)) }
        return .listening
    }
}
