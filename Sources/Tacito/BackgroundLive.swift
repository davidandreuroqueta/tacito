import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class BackgroundLive {
    private let context: AppContext
    private var transcription = BackgroundTranscription(interval: Live.recordingBackgroundInterval)
    private var panel = BackgroundTranscription(interval: Live.panelInterval)

    var isStillRecording: (URL) -> Bool = { _ in false }

    init(context: AppContext) { self.context = context }

    func check(recordingFolder folder: URL?) {
        let live = context.live
        let passiveLive = context.notebook.passiveLive
        if let folder, due(\.transcription, folder: folder) {
            launchIfMemoryAllows(\.transcription, folder: folder, name: "background transcription") { done in
                live.transcribe(folder: folder) { result in
                    if case .success(let catchUp) = result {
                        passiveLive.afterCatchUp(folder, mentions: catchUp.mentions)
                    }
                    done()
                }
            }
        }
        if let folder, due(\.panel, folder: folder) {
            launchIfMemoryAllows(\.panel, folder: folder, name: "the panel") { done in
                live.panel(folder: folder) { result in
                    passiveLive.panelReceived(folder, result)
                    done()
                }
            }
        }
    }

    private func due(_ schedule: ReferenceWritableKeyPath<BackgroundLive, BackgroundTranscription>, folder: URL) -> Bool
    {
        self[keyPath: schedule].review(
            now: Date(), recording: true, folder: folder.path, enabled: context.backgroundTranscription)
            == .measureMemory
    }

    private func launchIfMemoryAllows(
        _ schedule: ReferenceWritableKeyPath<BackgroundLive, BackgroundTranscription>, folder: URL, name: String,
        launch: @escaping (@escaping () -> Void) -> Void
    ) {
        context.live.freeMemory { [weak self] free in
            guard let self else { return }
            guard self[keyPath: schedule].decide(now: Date(), freeMemory: free) else {
                Log.write("live: skipping \(name) (free memory \(free.map { "\($0) %" } ?? "?"))")
                return
            }
            guard self.isStillRecording(folder) else {
                self[keyPath: schedule].finished(now: Date())
                return
            }
            launch { [weak self] in self?[keyPath: schedule].finished(now: Date()) }
        }
    }
}
