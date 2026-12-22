import Foundation
import TacitoCore

@MainActor
public final class PhoneImportQueue {
    public typealias Launch = @Sendable (ProcessRequest) -> Result<ProcessOutput, CommandFailure>

    public var onProgress: (ImportNotice) -> Void = { _ in }
    public var onImported: (ImportedMeeting) -> Void = { _ in }
    public var onFinished: (PhoneImportReport) -> Void = { _ in }
    private let invocation: () -> PipelineInvocation
    private let problem: () -> Phrase?
    private let launch: Launch
    private let worker = DispatchQueue(label: "tacito.phone-import", qos: .userInitiated)
    private var started = false
    private var running: URL?
    private var waiting: [URL] = []
    private var entries: [PhoneImportReport.Entry] = []

    public init(
        invocation: @escaping () -> PipelineInvocation, problem: @escaping () -> Phrase?, launch: Launch? = nil
    ) {
        self.invocation = invocation
        self.problem = problem
        self.launch = launch ?? { PipelineInvocation(python: $0.executable).run("import", $0) }
    }

    public func start() {
        started = true
        importNext()
    }

    public func add(_ files: [URL]) {
        for file in files where file != running && !waiting.contains(file) { waiting.append(file) }
        importNext()
    }

    private func importNext() {
        guard started, running == nil, !waiting.isEmpty else { return }
        if let problem = problem() {
            waiting = []
            finish(blocked: problem)
            return
        }
        let file = waiting.removeFirst()
        guard PhoneMeeting.isMeeting(file) else {
            record(.anotherKindOfFile, for: file)
            return
        }
        running = file
        let done = entries.count
        onProgress(.working(on: file.lastPathComponent, position: done + 1, total: done + 1 + waiting.count))
        let request = invocation().request(
            PhoneMeeting.arguments(file: file.path), timeout: PipelineBudget.importMeeting)
        worker.async { [weak self, launch] in
            let outcome = Self.outcome(launch(request))
            DispatchQueue.main.async { [weak self] in
                self?.running = nil
                self?.record(outcome, for: file)
            }
        }
    }

    private func record(_ outcome: PhoneImportOutcome, for file: URL) {
        entries.append(PhoneImportReport.Entry(file: file.lastPathComponent, outcome: outcome))
        switch outcome {
        case .imported(let meeting):
            Log.write("import: a meeting from the phone → \(URL(fileURLWithPath: meeting.folder).lastPathComponent)")
            onImported(meeting)
        case .alreadyThere: Log.write("import: the meeting was already there")
        case .anotherKindOfFile: Log.write("import: refused a file that is not a meeting from the phone")
        case .failed(let reason): Log.write("import: failed: \(reason.english)")
        }
        waiting.isEmpty ? finish() : importNext()
    }

    private func finish(blocked: Phrase? = nil) {
        if let blocked { Log.write("import: not started: \(blocked.english)") }
        let report = PhoneImportReport(entries: entries, blocked: blocked)
        entries = []
        onFinished(report)
    }

    nonisolated private static func outcome(_ result: Result<ProcessOutput, CommandFailure>) -> PhoneImportOutcome {
        switch result {
        case .success(let output): return PhoneMeeting.outcome(output: output.output, code: output.code)
        case .failure(let failure): return .failed(Phrase(text: failure.message, english: failure.english))
        }
    }
}
