import Foundation
import TacitoCore

@MainActor
public final class ProcessingQueue {
    public static let afterAnInterruptedRecordingIsQuiet: TimeInterval = 130
    public typealias Launch =
        @Sendable (ProcessRequest, @escaping (RunningProcess) -> Bool) -> Result<ProcessOutput, CommandFailure>

    public var invocation: PipelineInvocation
    public var onFinished: ((URL, Result<ProcessOutput, CommandFailure>) -> Void)?
    public private(set) var currentFolder: URL?
    public var isBeingRecorded: @MainActor (URL) -> Bool = { _ in false }
    private var waiting: [Job] = []
    private var tried: Set<URL> = []
    private let running = RunningSlot()
    private let worker = DispatchQueue(label: "tacito.processing", qos: .utility)
    private let launch: Launch

    private struct Job {
        let folder: URL
        let again: Bool
        var arguments: [String] { ["process", folder.path] + (again ? ["--force"] : []) }
    }

    public init(invocation: PipelineInvocation, launch: Launch? = nil) {
        self.invocation = invocation
        self.launch =
            launch ?? { request, onStart in
                PipelineInvocation(python: request.executable).run("process", request, onStart: onStart)
            }
    }

    public var busy: Bool { currentFolder != nil }
    public var pendingCount: Int { waiting.count }

    public func contains(_ folder: URL) -> Bool { currentFolder == folder || waiting.contains { $0.folder == folder } }

    public func enqueue(_ folder: URL, again: Bool = false) {
        guard !contains(folder) else { return }
        waiting.append(Job(folder: folder, again: again))
        startNext()
    }

    public func cancel() { running.current?.cancel() }

    public func resumeAtLaunch(secondLook: TimeInterval = afterAnInterruptedRecordingIsQuiet) {
        retryPending()
        DispatchQueue.main.asyncAfter(deadline: .now() + secondLook) { [weak self] in
            self?.retryPending(skipTried: true)
        }
    }

    public func retryPending(skipTried: Bool = false) {
        let request = invocation.request(["pending", "--json"], timeout: PipelineBudget.pending)
        let invocation = invocation
        worker.async { [weak self] in
            let found = invocation.command("pending", request) { output in
                PipelineCommand.read([String].self, Data(output.output.utf8)).map { .success($0) }
                    ?? .failure(CommandFailure(L10n.phrase("pending did not return a list (code %d)", output.code)))
            }
            guard case .success(let paths) = found else { return }
            DispatchQueue.main.async { [weak self] in
                self?.enqueuePending(paths.map { URL(fileURLWithPath: $0) }, skipTried: skipTried)
            }
        }
    }

    private func enqueuePending(_ folders: [URL], skipTried: Bool) {
        for folder in folders where !isBeingRecorded(folder) && !(skipTried && tried.contains(folder)) {
            enqueue(folder)
        }
    }

    private func startNext() {
        guard currentFolder == nil, !waiting.isEmpty else { return }
        let job = waiting.removeFirst()
        let folder = job.folder
        currentFolder = folder
        tried.insert(folder)
        Log.write("pipeline: processing \(folder.lastPathComponent)")
        let request = invocation.request(
            job.arguments, timeout: PipelineBudget.process,
            outputFile: folder.appendingPathComponent("pipeline.log"))
        let launch = launch
        let running = running
        worker.async { [weak self] in
            let result = launch(request) { handle in
                running.current = handle
                return true
            }
            running.current = nil
            DispatchQueue.main.async { [weak self] in self?.finish(folder, result) }
        }
    }

    private func finish(_ folder: URL, _ result: Result<ProcessOutput, CommandFailure>) {
        currentFolder = nil
        onFinished?(folder, result)
        startNext()
    }
}

final class RunningSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var process: RunningProcess?

    var current: RunningProcess? {
        get { lock.withLock { process } }
        set { lock.withLock { process = newValue } }
    }
}
