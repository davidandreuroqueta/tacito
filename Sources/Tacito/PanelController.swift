import AppKit
import TacitoCore
import TacitoSystem

@MainActor
final class PanelController {
    let model: PanelModel
    var commands: PipelineCommands?
    var me = Config.default.me
    private(set) var folder: URL?
    private var twoThirdsNotice = TwoThirdsNotice()
    private let player = AudioClipPlayer()
    private var briefInFlight: Set<URL> = []
    private var goalsEdited = false
    private var attendees: [Attendee] = []
    private let briefWrites = DispatchQueue(label: "tacito.brief.writes", qos: .userInitiated)

    init(model: PanelModel) {
        self.model = model
        player.onStop = { [weak model] in model?.playing = nil }
        model.onGoalsChanged = { [weak self] goals in self?.saveGoals(goals) }
        model.onCloseNotice = { [weak self] in
            self?.twoThirdsNotice.close()
            self?.model.goalsNotice = false
        }
        model.onOpenPrevious = { path in
            let meetingFolder = URL(fileURLWithPath: path)
            let transcript = meetingFolder.appendingPathComponent(MeetingFiles.transcriptMarkdown)
            NSWorkspace.shared.open(
                FileManager.default.fileExists(atPath: transcript.path) ? transcript : meetingFolder)
        }
        model.onPlayAt = { [weak self] atSeconds, key in self?.playAt(atSeconds, key) }
        model.onStopPlayback = { [weak self] in self?.stopPlayback() }
        model.onMarkTask = { [weak self] id, done in self?.markTask(id, done) }
        model.onSendTasks = { [weak self] action, ids in self?.sendTasks(action, ids) }
        model.onOpenURL = { NSWorkspace.shared.open($0) }
        model.onWriteEmail = { [weak self] in self?.writeEmail() }
        model.onCopy = { [weak self] in self?.copyEmail() }
        model.onOutlook = { [weak self] in self?.openOutlook() }
    }

    var withEvent: Bool { model.timing != nil }

    func load(_ meetingFolder: URL, fresh: Bool) {
        if fresh { reset(meetingFolder) }
        let meta = Archive.read(meetingFolder)
        let event = meta["event"] as? [String: Any]
        let start = (event?["start"] as? String).flatMap { Archive.iso.date(from: $0) }
        let end = (event?["end"] as? String).flatMap { Archive.iso.date(from: $0) }
        model.timing = start.flatMap { begin in end.flatMap { EventTiming(start: begin, end: $0) } }
        attendees = ((event?["attendees"] as? [[String: Any]]) ?? []).compactMap { attendee in
            (attendee["name"] as? String).map { Attendee(name: $0, email: attendee["email"] as? String) }
        }
        loadBrief(meetingFolder)
        reloadSummary(meetingFolder)
        if model.email == nil,
            let text = try? String(
                contentsOf: MeetingFiles.url(After.emailFileName, in: meetingFolder), encoding: .utf8),
            var draft = After.readEmail(text)
        {
            draft.to = After.recipients(attendees, me: me)
            model.email = draft
        }
    }

    private func reset(_ meetingFolder: URL) {
        stopPlayback()
        folder = meetingFolder
        twoThirdsNotice = TwoThirdsNotice()
        goalsEdited = false
        model.goalsNotice = false
        model.afterError = nil
        model.briefError = nil
        model.jump = nil
        model.email = nil
        model.busyActions = []
    }

    private func loadBrief(_ meetingFolder: URL) {
        let brief = (try? Data(contentsOf: MeetingFiles.url(Before.fileName, in: meetingFolder))).flatMap(Before.read)
        model.briefLoading = briefInFlight.contains(meetingFolder)
        model.brief = (brief?.briefMd.isEmpty == false || brief?.previous.isEmpty == false) ? brief : nil
        if !goalsEdited { model.goals = brief?.goals ?? [] }
    }

    func heartbeat(_ now: Date, recording: Bool) {
        model.now = now
        guard recording else {
            model.goalsNotice = false
            return
        }
        twoThirdsNotice.review(now: now, timing: model.timing, pending: model.pendingCount)
        if model.goalsNotice != twoThirdsNotice.visible { model.goalsNotice = twoThirdsNotice.visible }
    }

    func drop() {
        stopPlayback()
        folder = nil
    }

    func briefLaunched(_ meetingFolder: URL) {
        briefInFlight.insert(meetingFolder)
        if folder == meetingFolder {
            model.briefLoading = true
            model.briefError = nil
        }
    }

    func briefFinished(_ meetingFolder: URL, _ result: Result<Brief, CommandFailure>) {
        briefInFlight.remove(meetingFolder)
        guard folder == meetingFolder else { return }
        model.briefLoading = false
        if case .failure(let failure) = result { model.briefError = failure.message }
        if goalsEdited, case .success(let brief) = result {
            let localGoals = model.goals.filter { goal in !brief.goals.contains { $0.text == goal.text } }
            saveGoals(brief.goals + localGoals)
        }
        loadBrief(meetingFolder)
    }

    private func saveGoals(_ goals: [Goal]) {
        goalsEdited = true
        model.goals = goals
        guard let folder else { return }
        Task { [briefWrites] in
            do {
                try await MeetingLock.inBackground(on: briefWrites) {
                    try Archive.rewrite(Before.fileName, in: folder) { Before.withGoals($0, goals: goals) }
                }
                model.goalsError = nil
            } catch {
                Log.write("brief: not saving the goals: \(PhraseArgument.english(of: error))")
                model.goalsError = L10n.text("I could not save the goals: %@", error.localizedDescription)
            }
        }
        twoThirdsNotice.review(now: model.now, timing: model.timing, pending: model.pendingCount)
        model.goalsNotice = twoThirdsNotice.visible
    }

    private func playAt(_ atSeconds: Double, _ key: String) {
        stopPlayback()
        guard let folder else { return }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let lines =
            (try? Data(contentsOf: MeetingFiles.url(MeetingTranscript.fileName, in: folder))).map {
                MeetingTranscript.lines($0, me: me)
            } ?? []
        if let line = MeetingTranscript.line(at: atSeconds, in: lines) {
            play(line, key)
            return
        }
        guard let name = After.audio(files: files) else {
            model.afterError = L10n.text("I cannot find the others' audio (others.m4a) in the folder.")
            return
        }
        do {
            try player.play(folder.appendingPathComponent(name), from: After.audioStart(at: atSeconds))
            model.playing = key
        } catch {
            model.afterError = L10n.text("I cannot play %@: %@", name, error.localizedDescription)
        }
    }

    func play(_ turn: Turn, _ key: String) {
        stopPlayback()
        guard let folder else { return }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard let cue = MeetingTranscript.cue(for: turn, files: files) else {
            model.afterError = L10n.text("I cannot find the audio of this meeting in its folder.")
            return
        }
        do {
            try player.play(folder.appendingPathComponent(cue.file), from: cue.start, seconds: cue.seconds)
            model.playing = key
            model.afterError = nil
        } catch {
            model.afterError = L10n.text("I cannot play %@: %@", cue.file, error.localizedDescription)
        }
    }

    func stopPlayback() {
        player.stop()
        model.playing = nil
    }
}
