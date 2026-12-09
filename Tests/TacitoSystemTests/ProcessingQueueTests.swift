import TacitoCore
import XCTest

@testable import TacitoSystem

@MainActor
final class ProcessingQueueTests: XCTestCase {
    private final class Gate: @unchecked Sendable {
        let release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var requests: [ProcessRequest] = []
        var started: [String] { lock.withLock { requests.map { $0.arguments.last ?? "" } } }
        var last: ProcessRequest? { lock.withLock { requests.last } }
        func record(_ request: ProcessRequest) { lock.withLock { requests.append(request) } }
    }

    private func queue(_ gate: Gate) -> ProcessingQueue {
        ProcessingQueue(invocation: PipelineInvocation(python: "/usr/bin/false")) { request, _ in
            gate.record(request)
            gate.release.wait()
            return .success(ProcessOutput(output: "", errors: "", code: 0, duration: 0))
        }
    }

    func testProcessesOneFolderAtATimeInOrder() {
        let gate = Gate()
        let queue = queue(gate)
        let finished = expectation(description: "both finished")
        finished.expectedFulfillmentCount = 2
        var order: [String] = []
        queue.onFinished = { folder, _ in
            order.append(folder.lastPathComponent)
            finished.fulfill()
        }
        queue.enqueue(URL(fileURLWithPath: "/meetings/a"))
        queue.enqueue(URL(fileURLWithPath: "/meetings/b"))
        XCTAssertTrue(queue.busy)
        XCTAssertEqual(queue.pendingCount, 1)
        XCTAssertTrue(queue.contains(URL(fileURLWithPath: "/meetings/b")))
        gate.release.signal()
        gate.release.signal()
        wait(for: [finished], timeout: 5)
        XCTAssertEqual(order, ["a", "b"])
        XCTAssertEqual(gate.started, ["/meetings/a", "/meetings/b"])
        XCTAssertFalse(queue.busy)
    }

    func testAFolderAlreadyQueuedIsNotQueuedTwice() {
        let gate = Gate()
        let queue = queue(gate)
        let folder = URL(fileURLWithPath: "/meetings/a")
        queue.enqueue(folder)
        queue.enqueue(folder)
        queue.enqueue(URL(fileURLWithPath: "/meetings/b"))
        queue.enqueue(URL(fileURLWithPath: "/meetings/b"))
        XCTAssertEqual(queue.pendingCount, 1)
        gate.release.signal()
        gate.release.signal()
    }

    func testProcessingWritesToTheFolderLogWithALongBudget() {
        let gate = Gate()
        let seen = expectation(description: "request")
        let queue = ProcessingQueue(invocation: PipelineInvocation(python: "/venv/python")) { request, _ in
            gate.record(request)
            seen.fulfill()
            return .failure(CommandFailure("boom"))
        }
        queue.enqueue(URL(fileURLWithPath: "/meetings/a"))
        wait(for: [seen], timeout: 5)
        let captured = gate.last
        XCTAssertEqual(captured?.executable, "/venv/python")
        XCTAssertEqual(captured?.arguments, ["-I", "-m", "tacito", "process", "/meetings/a"])
        XCTAssertEqual(captured?.outputFile?.lastPathComponent, "pipeline.log")
        XCTAssertEqual(captured?.timeout, PipelineBudget.process)
    }

    func testAFailedRunIsReportedAndTheQueueMovesOn() {
        let queue = ProcessingQueue(invocation: PipelineInvocation(python: "/usr/bin/false")) { _, _ in
            .failure(CommandFailure("did not answer"))
        }
        let finished = expectation(description: "finished")
        queue.onFinished = { _, result in
            XCTAssertEqual(result.map(\.code), .failure(CommandFailure("did not answer")))
            finished.fulfill()
        }
        queue.enqueue(URL(fileURLWithPath: "/meetings/a"))
        wait(for: [finished], timeout: 5)
        XCTAssertFalse(queue.busy)
    }
}
