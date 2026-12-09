import TacitoCore
import XCTest

@testable import TacitoSystem

final class ProcessRunnerTests: XCTestCase {
    private func shell(_ script: String, timeout: Double = 10, input: Data? = nil, grace: Double = 3)
        -> ProcessRequest
    {
        ProcessRequest(
            executable: "/bin/sh", arguments: ["-c", script], timeout: timeout, input: input, killGrace: grace)
    }

    func testCapturesOutputErrorsAndExitCode() throws {
        let output = try ProcessRunner.run(shell("echo out; echo err >&2; exit 3")).get()
        XCTAssertEqual(output.output, "out\n")
        XCTAssertEqual(output.errors, "err")
        XCTAssertEqual(output.code, 3)
    }

    func testInputTravelsThroughAPipeNotAFile() throws {
        let script = #"if [ -p /dev/stdin ]; then printf 'pipe:'; fi; cat"#
        let output = try ProcessRunner.run(shell(script, input: Data("secret\n".utf8))).get()
        XCTAssertEqual(output.output, "pipe:secret\n")
    }

    func testWithoutInputStandardInputIsEmpty() throws {
        XCTAssertEqual(try ProcessRunner.run(shell("cat; echo done")).get().output, "done\n")
    }

    func testOutputLargerThanAPipeBufferDoesNotBlock() throws {
        let output = try ProcessRunner.run(shell("head -c 300000 /dev/zero | tr '\\0' 'x'")).get()
        XCTAssertEqual(output.output.count, 300_000)
    }

    func testCapturedOutputIsCapped() throws {
        let bytes = ProcessRunner.maxCapturedBytes + 100_000
        let output = try ProcessRunner.run(shell("head -c \(bytes) /dev/zero | tr '\\0' 'x'")).get()
        XCTAssertEqual(output.output.utf8.count, ProcessRunner.maxCapturedBytes)
    }

    func testHungProcessTimesOut() {
        let started = Date()
        let result = ProcessRunner.run(shell("exec sleep 30", timeout: 0.3, grace: 0.5))
        XCTAssertEqual(result, .failure(.timedOut(seconds: 0.3)))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testProcessIgnoringTerminateIsKilled() {
        let started = Date()
        let result = ProcessRunner.run(shell("trap '' TERM; exec sleep 30", timeout: 0.3, grace: 0.5))
        XCTAssertEqual(result, .failure(.timedOut(seconds: 0.3)))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testChildHoldingTheOutputOpenDoesNotBlockTheResult() throws {
        let started = Date()
        let output = try ProcessRunner.run(shell("sleep 30 & echo parent")).get()
        XCTAssertEqual(output.output, "parent\n")
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testCancellationStopsTheProcess() {
        let started = Date()
        let result = ProcessRunner.run(shell("exec sleep 30", grace: 0.5)) { running in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { running.cancel() }
            return true
        }
        XCTAssertEqual(result, .failure(.cancelled))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testRefusingToStartCancelsAtOnce() {
        XCTAssertEqual(ProcessRunner.run(shell("exec sleep 30", grace: 0.5)) { _ in false }, .failure(.cancelled))
    }

    func testMissingExecutableCannotStart() {
        let request = ProcessRequest(executable: "/nonexistent/python", arguments: [], timeout: 5)
        guard case .failure(.cannotStart) = ProcessRunner.run(request) else {
            return XCTFail("cannotStart expected")
        }
    }

    func testOutputFileIsAppendedOnEveryAttempt() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        for attempt in ["first", "second"] {
            var request = shell("echo \(attempt); echo oops >&2")
            request.outputFile = file
            _ = try ProcessRunner.run(request).get()
        }
        let log = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(log.contains("first\noops\n"))
        XCTAssertTrue(log.contains("second\noops\n"))
        XCTAssertEqual(log.components(separatedBy: "--- ").count, 3)
    }

    func testFailuresDescribeThemselvesInEnglish() {
        XCTAssertEqual(ProcessFailure.timedOut(seconds: 2).english, "timed out after 2 s")
        XCTAssertEqual(
            ProcessFailure.cannotStart(Phrase(text: "no existe", english: "NSCocoaErrorDomain 4")).english,
            "cannot start: NSCocoaErrorDomain 4")
    }
}
