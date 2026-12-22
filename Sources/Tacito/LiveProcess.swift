import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class LiveProcess {
    private let invocation: () -> PipelineInvocation
    private let queriesQueue = DispatchQueue(label: "tacito.live.queries", qos: .userInitiated)
    private let backgroundQueue = DispatchQueue(label: "tacito.live.background", qos: .utility)
    private let readQueue = DispatchQueue(label: "tacito.live.read", qos: .utility)
    private let cardsQueue = DispatchQueue(label: "tacito.live.cards", qos: .utility)
    private let background = BackgroundSlot<RunningProcess>()

    init(invocation: @escaping () -> PipelineInvocation) { self.invocation = invocation }

    func query(
        folder: URL, mode: LiveMode, question: String?,
        then deliver: @escaping @MainActor @Sendable (LiveResult) -> Void
    ) {
        launch(
            "live \(mode.rawValue)", Live.arguments(folder: folder.path, mode: mode),
            input: Live.input(mode: mode, question: question), on: queriesQueue
        ) { (result: Result<LiveAnswer, CommandFailure>) in
            switch result {
            case .success(let answer): deliver(.answer(answer))
            case .failure(let failure): deliver(.error(failure.message))
            }
        }
    }

    func transcribe(folder: URL, then deliver: @escaping @MainActor @Sendable (Result<CatchUp, CommandFailure>) -> Void)
    {
        inBackground("live: background transcription", ["live", folder.path, "--transcribe"], then: deliver)
    }

    func panel(folder: URL, then deliver: @escaping @MainActor @Sendable (Result<LivePanel, CommandFailure>) -> Void) {
        inBackground("live: panel", LiveTranscript.panelArguments(folder: folder.path), then: deliver)
    }

    func segments(
        folder: URL, since: Double,
        then deliver: @escaping @MainActor @Sendable (Result<SegmentsResponse, CommandFailure>) -> Void
    ) {
        let arguments = LiveTranscript.segmentsArguments(folder: folder.path, since: since)
        launch("live: segments", arguments, on: readQueue, then: deliver)
    }

    func cards(
        folder: URL, then deliver: @escaping @MainActor @Sendable (Result<CardsResponse, CommandFailure>) -> Void
    ) {
        launch("live: cards", LiveTranscript.cardsArguments(folder: folder.path), on: cardsQueue, then: deliver)
    }

    func cancelBackground() { background.cancelAll() }

    func freeMemory(then deliver: @escaping @MainActor @Sendable (Int?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let request = ProcessRequest(
                executable: "/usr/bin/memory_pressure", arguments: [], timeout: PipelineBudget.memoryProbe)
            let free = try? ProcessRunner.run(request).map { Live.freeMemory($0.output) }.get()
            DispatchQueue.main.async { deliver(free ?? nil) }
        }
    }

    private func inBackground<T: Decodable & Sendable>(
        _ name: String, _ arguments: [String],
        then deliver: @escaping @MainActor @Sendable (Result<T, CommandFailure>) -> Void
    ) {
        let slot = background
        let ticket = slot.ticket
        let invocation = invocation()
        let request = invocation.request(arguments, timeout: Live.budget)
        backgroundQueue.async {
            var started: RunningProcess?
            let result = invocation.command(
                name, request,
                onStart: { process in
                    started = process
                    return slot.register(process, ticket: ticket)
                },
                interpret: { PipelineCommand.parse(T.self, output: $0.output, code: $0.code) })
            if let started { slot.finished(started) }
            DispatchQueue.main.async { deliver(result) }
        }
    }

    private func launch<T: Decodable & Sendable>(
        _ name: String, _ arguments: [String], input: Data? = nil, on queue: DispatchQueue,
        then deliver: @escaping @MainActor @Sendable (Result<T, CommandFailure>) -> Void
    ) {
        let invocation = invocation()
        let request = invocation.request(arguments, timeout: Live.budget, input: input)
        queue.async {
            let result = invocation.command(name, request) {
                PipelineCommand.parse(T.self, output: $0.output, code: $0.code)
            }
            DispatchQueue.main.async { deliver(result) }
        }
    }
}
