import AVFoundation
import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class PermissionsModel {
    private let context: AppContext
    private(set) var systemAudioProblem: Phrase?
    private var audioProbed = false
    private var notifications: (state: PermissionState, isAlert: Bool) = (.undecided, false)
    var onChange: () -> Void = {}

    init(context: AppContext) { self.context = context }

    func request(then ready: (() -> Void)? = nil) {
        let group = DispatchGroup()
        group.enter()
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            Log.write("microphone: \(granted ? "allowed" : "NOT allowed")")
            group.leave()
        }
        if context.config.useCalendar { context.calendar.requestPermission() }
        group.enter()
        Task { @MainActor in
            systemAudioProblem = await SystemAudioCapture.probePermission()
            audioProbed = true
            Log.write("system audio: \(systemAudioProblem?.english ?? "probe tap OK")")
            group.leave()
        }
        group.enter()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.refresh { group.leave() }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let missing = self.rows().filter { $0.state.missing }.map(\.id)
            Log.write(
                "permissions: " + (missing.isEmpty ? "all in order" : "missing: " + missing.joined(separator: ", ")))
            self.onChange()
            ready?()
        }
    }

    func refresh(then ready: (() -> Void)? = nil) {
        context.prompts.refreshSettings { [weak self] state, isAlert in
            self?.notifications = (state, isAlert)
            self?.onChange()
            ready?()
        }
    }

    func rows() -> [PermissionRow] {
        let problems = [context.configStore.problem?.message, context.config.pipelineProblem()?.text].compactMap { $0 }
        let pipeline = problems.isEmpty ? [] : [PermissionRows.pipeline(problems.joined(separator: " · "))]
        let audio: PermissionState = !audioProbed ? .undecided : (systemAudioProblem == nil ? .allowed : .denied)
        return pipeline + [
            PermissionRows.microphone(AVCaptureDevice.authorizationStatus(for: .audio)),
            PermissionRows.systemAudio(audio, problem: systemAudioProblem?.text),
            PermissionRows.calendar(enabled: context.config.useCalendar),
            PermissionRows.notifications(notifications.state, isAlert: notifications.isAlert),
            PermissionRows.screen(),
        ]
    }
}
