import TacitoCore
import XCTest

@testable import TacitoSystem

@MainActor
final class PhoneImportQueueTests: XCTestCase {
    private final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [ProcessRequest] = []
        var all: [ProcessRequest] { lock.withLock { stored } }
        func record(_ request: ProcessRequest) { lock.withLock { stored.append(request) } }
    }

    private let requests = Requests()

    private func queue(problem: Phrase? = nil, answer: @escaping @Sendable (String) -> String) -> PhoneImportQueue {
        let requests = requests
        return PhoneImportQueue(
            invocation: { PipelineInvocation(python: "/venv/python") }, problem: { problem },
            launch: { request in
                requests.record(request)
                let output = answer(request.arguments.last ?? "")
                return .success(ProcessOutput(output: output, errors: "", code: 0, duration: 0))
            })
    }

    private func file(_ name: String) -> URL { URL(fileURLWithPath: "/downloads/\(name)") }

    nonisolated private static func imported(_ path: String) -> String {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return #"{"folder": "/m/\#(name)", "state": "recorded", "title": "\#(name)", "already_imported": false}"#
    }

    private func report(of queue: PhoneImportQueue, adding files: [URL]) -> PhoneImportReport? {
        let finished = expectation(description: "finished")
        var report: PhoneImportReport?
        queue.onFinished = {
            report = $0
            finished.fulfill()
        }
        queue.start()
        queue.add(files)
        wait(for: [finished], timeout: 5)
        return report
    }

    func testImportsOneFileAtATimeAndHandsOverEachMeeting() {
        let queue = queue(answer: Self.imported)
        var progress: [String] = []
        var meetings: [String] = []
        queue.onProgress = { progress.append($0.text) }
        queue.onImported = { meetings.append($0.title) }
        let report = report(of: queue, adding: [file("a.tacito"), file("b.tacito"), file("a.tacito")])
        XCTAssertEqual(meetings, ["a", "b"])
        XCTAssertEqual(report?.entries.map(\.file), ["a.tacito", "b.tacito"])
        XCTAssertEqual(
            progress,
            [
                ImportNotice.working(on: "a.tacito", position: 1, total: 2).text,
                ImportNotice.working(on: "b.tacito", position: 2, total: 2).text,
            ])
        XCTAssertEqual(
            requests.all.map(\.arguments),
            [
                ["-I", "-m", "tacito", "import", "/downloads/a.tacito"],
                ["-I", "-m", "tacito", "import", "/downloads/b.tacito"],
            ])
        XCTAssertEqual(requests.all.first?.timeout, PipelineBudget.importMeeting)
    }

    func testAFileBeingImportedIsNotImportedTwice() {
        let queue = queue(answer: Self.imported)
        let again = [file("a.tacito")]
        queue.onProgress = { [weak queue] _ in queue?.add(again) }
        let report = report(of: queue, adding: again)
        XCTAssertEqual(report?.entries.map(\.file), ["a.tacito"])
        XCTAssertEqual(requests.all.count, 1)
    }

    func testFilesWaitUntilTheAppHasStarted() {
        let queue = queue(answer: Self.imported)
        let started = expectation(description: "started")
        started.isInverted = true
        queue.onProgress = { _ in started.fulfill() }
        queue.add([file("a.tacito")])
        wait(for: [started], timeout: 0.1)
        XCTAssertEqual(requests.all.count, 0)
        XCTAssertEqual(report(of: queue, adding: [])?.meetingToOpen?.title, "a")
    }

    func testAnotherKindOfFileNeverReachesThePipeline() {
        let report = report(of: queue(answer: Self.imported), adding: [file("budget.pdf")])
        XCTAssertEqual(report?.entries, [.init(file: "budget.pdf", outcome: .anotherKindOfFile)])
        XCTAssertEqual(requests.all.count, 0)
    }

    func testAMeetingAlreadyThereIsNotHandedOverAgain() {
        let queue = queue { _ in #"{"folder": "/m/a", "state": "error", "title": "A", "already_imported": true}"# }
        queue.onImported = { _ in XCTFail("nothing new was imported") }
        let report = report(of: queue, adding: [file("a.tacito")])
        XCTAssertEqual(report?.entries.first?.outcome, .alreadyThere(ImportedMeeting(folder: "/m/a", title: "A")))
    }

    func testWithoutAPipelineNothingIsLaunched() {
        let problem = Phrase(verbatim: "Run the installer")
        let report = report(
            of: queue(problem: problem, answer: Self.imported), adding: [file("a.tacito"), file("b.tacito")])
        XCTAssertEqual(report, PhoneImportReport(entries: [], blocked: problem))
        XCTAssertEqual(requests.all.count, 0)
    }

    func testAPipelineThatCannotStartIsReported() {
        let queue = PhoneImportQueue(
            invocation: { PipelineInvocation(python: "/nonexistent/python") }, problem: { nil })
        let report = report(of: queue, adding: [file("a.tacito")])
        guard case .failed(let reason)? = report?.entries.first?.outcome else { return XCTFail("failure expected") }
        XCTAssertTrue(reason.english.hasPrefix("the pipeline does not start"))
    }
}
