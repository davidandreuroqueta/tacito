import AppKit
import SwiftUI
import TacitoCore

struct ProfileTask: Identifiable, Equatable {
    var task: OpenTask
    var number: Int?
    var done = false
    var key: String { (task.folder ?? "") + "#" + task.text }
    var id: String { key }
}

struct ProfileVoice: Equatable, Sendable {
    var folder: URL
    var voice: Voice
}

@MainActor
final class PeopleModel: ObservableObject {
    @Published var all: [PersonEntry] = []
    @Published var filter = ""
    @Published var loading = false
    @Published var error: String?
    @Published var selected: PersonEntry?
    @Published var profile: PersonProfile?
    @Published var profileLoading = false
    @Published var profileError: String?
    @Published var tasks: [ProfileTask] = []
    @Published var voice: ProfileVoice?
    @Published var embeddings = 0
    @Published var playing = false
    @Published var withVoices: Set<String> = []

    var refresh: () -> Void = {}
    var open: (PersonEntry) -> Void = { _ in }
    var back: () -> Void = {}
    var openMeeting: (String) -> Void = { _ in }
    var openVoices: (String, String) -> Void = { _, _ in }
    var mark: (ProfileTask) -> Void = { _ in }
    var playSample: () -> Void = {}

    var visible: [PersonEntry] { People.filter(all, filter) }
}

@MainActor
final class PeopleControl {
    let model = PeopleModel()
    private let commands: PipelineCommands?
    private let me: String
    private let invitees: () -> [String]
    private let player = AudioClipPlayer()
    nonisolated static var library: String {
        ConfigFiles.readable(ConfigFiles.path("voices.json"), legacy: ConfigFiles.legacyPath("voices.json"))
    }

    init(commands: PipelineCommands?, me: String, invitees: @escaping () -> [String]) {
        self.commands = commands
        self.me = me
        self.invitees = invitees
        model.refresh = { [weak self] in self?.loadList() }
        model.open = { [weak self] person in self?.open(person) }
        model.back = { [weak self] in
            self?.stopVoice()
            self?.model.selected = nil
        }
        model.mark = { [weak self] task in self?.mark(task) }
        model.playSample = { [weak self] in self?.playSample() }
        player.onStop = { [weak self] in self?.model.playing = false }
    }

    func loadList() {
        guard let commands, !model.loading else { return }
        model.loading = true
        let today = invitees()
        commands.list(500) { [weak self] listed in
            guard let self else { return }
            guard case .success(let meetings) = listed else {
                self.model.loading = false
                if case .failure(let failure) = listed {
                    self.model.error = L10n.text("I could not read the meetings: %@", failure.message)
                }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let voices = (try? Data(contentsOf: URL(fileURLWithPath: Self.library))).map(People.knownVoices) ?? [:]
                let participation = meetings.map {
                    IndexParticipation(date: $0.date, participants: $0.participants ?? [])
                }
                let list = People.select(
                    index: participation, invited: today, known: Array(voices.keys), me: self.me)
                DispatchQueue.main.async {
                    self.model.loading = false
                    self.model.all = list
                    self.model.error =
                        meetings.isEmpty && list.isEmpty ? L10n.text("No meetings in the index yet.") : nil
                }
            }
        }
    }

    private func open(_ person: PersonEntry) {
        stopVoice()
        model.selected = person
        model.profile = nil
        model.profileError = nil
        model.tasks = []
        model.voice = nil
        model.withVoices = []
        model.profileLoading = true
        let voices = (try? Data(contentsOf: URL(fileURLWithPath: Self.library))).map(People.knownVoices) ?? [:]
        model.embeddings = voices.first { People.isSame(person.name, $0.key) }?.value ?? 0
        guard let commands else {
            model.profileLoading = false
            return
        }
        commands.person(person.email ?? person.name) { [weak self] response in
            guard let self, self.model.selected == person else { return }
            switch response {
            case .failure(let failure):
                self.model.profileLoading = false
                self.model.profileError = failure.message
            case .success(let profile):
                self.complete(profile, person: person)
            }
        }
    }

    private func complete(_ profile: PersonProfile, person: PersonEntry) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tasks = PeopleControl.profileTasks(profile.openTasks)
            var voice: ProfileVoice?
            var withVoices: Set<String> = []
            for meeting in profile.meetings {
                let folder = URL(fileURLWithPath: meeting.folder)
                guard
                    let file = (try? Data(contentsOf: MeetingFiles.url(Voices.fileName, in: folder))).flatMap(
                        Voices.read)
                else { continue }
                withVoices.insert(meeting.folder)
                if voice == nil, let match = People.voice(person.name, in: file.voices) {
                    voice = ProfileVoice(folder: folder, voice: match)
                }
            }
            DispatchQueue.main.async { [weak self, voice, withVoices] in
                guard let self, self.model.selected == person else { return }
                self.model.profile = profile
                self.model.tasks = tasks
                self.model.voice = voice
                self.model.withVoices = withVoices
                self.model.profileLoading = false
            }
        }
    }

    nonisolated private static func profileTasks(_ openTasks: [OpenTask]) -> [ProfileTask] {
        openTasks.map { openTask in
            let data = openTask.folder.flatMap {
                try? Data(contentsOf: MeetingFiles.url(After.fileName, in: URL(fileURLWithPath: $0)))
            }
            let stored = People.task(openTask.text, in: data.flatMap(After.read))
            return ProfileTask(task: openTask, number: stored?.id, done: stored?.done ?? false)
        }
    }

    private func mark(_ task: ProfileTask) {
        guard let commands, let id = task.number, let folder = task.task.folder else { return }
        let done = !task.done
        if let index = model.tasks.firstIndex(where: { $0.key == task.key }) { model.tasks[index].done = done }
        let arguments = After.taskArguments(folder: folder, id: id, text: task.task.text, done: done)
        commands.decoded(TaskResponse.self, "task", arguments) { [weak self] response in
            guard let self, let index = self.model.tasks.firstIndex(where: { $0.key == task.key }) else { return }
            switch response {
            case .success(let marked): self.model.tasks[index].done = marked.task.done
            case .failure(let failure):
                self.model.tasks[index].done = task.done
                self.model.profileError = L10n.text("I could not mark the task: %@", failure.message)
            }
        }
    }

    private func playSample() {
        if model.playing {
            stopVoice()
            return
        }
        guard let sample = model.voice else { return }
        if let failure = player.play(sample.voice, in: sample.folder) {
            model.profileError = failure
        } else {
            model.playing = true
        }
    }

    func stopVoice() {
        player.stop()
        model.playing = false
    }
}
