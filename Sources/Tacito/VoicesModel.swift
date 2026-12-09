import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class VoicesModel: ObservableObject {
    @Published var title = ""
    @Published var voices: [Voice] = []
    @Published var invitees: [String] = []
    @Published var typed: [String: String] = [:]
    @Published var playing: String?
    @Published var saving = false
    @Published var state = ""
    @Published var error = ""
    private(set) var folder: URL?
    private let player = AudioClipPlayer()
    let commands: PipelineCommands
    var onSave: (URL) -> Void = { _ in }
    var close: () -> Void = {}

    init(commands: PipelineCommands) {
        self.commands = commands
        player.onStop = { [weak self] in self?.playing = nil }
    }

    func load(_ meetingFolder: URL, title: String) {
        stop()
        if folder != meetingFolder { saving = false }
        folder = meetingFolder
        self.title = title
        state = ""
        error = ""
        let file = (try? Data(contentsOf: MeetingFiles.url(Voices.fileName, in: meetingFolder))).flatMap(Voices.read)
        voices = file?.voices ?? []
        invitees = file?.invitees ?? []
        typed = Voices.typedNames(voices)
        if file == nil {
            error = L10n.text(
                "This meeting has no separated voices (it predates the feature or the separation failed).")
        }
    }

    var hasChanges: Bool { !Voices.changes(voices, typed: typed).isEmpty }

    func playSample(_ voice: Voice) {
        if playing == voice.id {
            stop()
            return
        }
        guard let folder else { return }
        if let failure = player.play(voice, in: folder) {
            error = failure
        } else {
            playing = voice.id
        }
    }

    func stop() {
        player.stop()
        playing = nil
    }

    func store() {
        guard let folder else { return }
        let changes = Voices.changes(voices, typed: typed)
        guard !changes.isEmpty,
            let data = try? JSONSerialization.data(withJSONObject: changes),
            let json = String(data: data, encoding: .utf8)
        else {
            close()
            return
        }
        stop()
        saving = true
        error = ""
        state = L10n.text("Saving and rebuilding the transcript…")
        commands.run(
            "name-voices", ["name-voices", folder.path, json], queue: .after, timeout: PipelineBudget.nameVoices,
            interpret: { Voices.namingOutcome($0.output, code: $0.code) },
            then: { [weak self] saved in self?.finishSaving(folder, changes: changes, saved) })
    }

    private func finishSaving(_ folder: URL, changes: [String: String], _ saved: Result<Void, CommandFailure>) {
        if case .success = saved {
            Log.write("voices: named in \(folder.lastPathComponent): \(changes.keys.sorted().joined(separator: ", "))")
        }
        onSave(folder)
        guard self.folder == folder else { return }
        saving = false
        load(folder, title: title)
        switch saved {
        case .success: state = L10n.text("Saved. The transcript now has the names.")
        case .failure(let failure):
            error = L10n.text("I could not save everything: ") + failure.message + L10n.text(". Press Save again.")
        }
    }
}
