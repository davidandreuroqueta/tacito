import Foundation
import TacitoCore

@MainActor
struct MainWindowBinding {
    let delegate: AppDelegate

    func bind(_ model: MainModel) {
        model.assistantOpen = Preferences.assistantOpen
        model.remembersAssistant = true
        bindRecording(model)
        bindMeetings(model)
        bindPlugins(model)
        bindPreferences(model)
    }

    private func bindRecording(_ model: MainModel) {
        model.record = { [weak delegate] in delegate?.recordDetectedMeeting() }
        model.stop = { [weak delegate] in delegate?.stopRecording() }
        model.newNote = { [weak delegate] in delegate?.newNote() }
        model.openNotes = { [weak delegate] in delegate?.showNotes() }
        model.quit = { [weak delegate] in delegate?.quit() }
        model.dismissError = { [weak delegate] in delegate?.context.dismissError() }
    }

    private func bindMeetings(_ model: MainModel) {
        model.search = { [weak delegate] in delegate?.showSearch() }
        model.searchText = { [weak delegate] query in delegate?.search(query) }
        model.openFolder = { [weak delegate] in delegate?.openMeetingsFolder() }
        model.openMeeting = { [weak delegate] meeting in delegate?.workspace.open(meeting.folder) }
        model.importMeetings = { [weak delegate] files in delegate?.importMeetings(files) }
        model.copyRecordingNotice = { [weak delegate] in delegate?.workspace.copyRecordingNotice() }
        model.refreshUpcoming = { [weak delegate] in delegate?.workspace.refreshUpcoming() }
        model.leaveMeeting = { [weak delegate] in delegate?.workspace.stopPlayback() }
        model.refreshConnections = { [weak delegate] in delegate?.workspace.refreshConnections() }
        delegate.workspace.editNotes = { [weak delegate] folder in delegate?.notes.edit(folder) }
        delegate.workspace.openVoices = { [weak delegate] folder, title in delegate?.openVoices(folder, title: title) }
        model.openVoices = { [weak delegate] meeting in
            delegate?.openVoices(URL(fileURLWithPath: meeting.folder), title: meeting.title)
        }
        delegate.searchWindow.model.openVoices = model.openVoices
        let people = delegate.people.model
        people.openMeeting = { [weak delegate] folder in
            delegate?.workspace.open(folder)
            delegate?.showWindow(reason: .menu)
        }
        people.openVoices = { [weak delegate] folder, title in
            delegate?.openVoices(URL(fileURLWithPath: folder), title: title)
        }
        delegate.voices.model.onSave = { [weak delegate] _ in delegate?.context.refreshRecent() }
    }

    private func bindPlugins(_ model: MainModel) {
        let plugins = delegate.plugins
        model.loadPlugins = { plugins.refresh() }
        model.enablePlugin = { plugins.enable($0) }
        model.disablePlugin = { plugins.disable($0) }
        model.setPluginConfig = { plugins.setConfig(name: $0, key: $1, value: $2) }
    }

    private func bindPreferences(_ model: MainModel) {
        model.setBackgroundTranscription = { [weak delegate] enabled in
            Preferences.backgroundTranscription = enabled
            delegate?.repaint()
        }
        model.setTranscription = { [weak delegate] enabled in
            Preferences.showLiveTranscript = enabled
            delegate?.context.notebook.showTranscript = enabled
            delegate?.repaint()
        }
        model.setScreen = { [weak delegate] enabled in
            Preferences.withScreen = enabled
            if enabled { delegate?.requestScreenPermission() }
            delegate?.repaint()
        }
        model.setOpenNotes = { [weak delegate] enabled in
            Preferences.openNotes = enabled
            delegate?.repaint()
        }
        model.setLoginItem = { [weak delegate] _ in
            delegate?.toggleLoginItem()
            delegate?.repaint()
        }
    }
}
