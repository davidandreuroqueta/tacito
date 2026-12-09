import TacitoCore
import XCTest

@testable import TacitoSystem

final class MeetingLockTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("meeting-lock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Archive.write(["title": "Acme sync", "state": "recorded"], in: folder)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private var lockPath: String { folder.appendingPathComponent(".meeting.lock").path }

    private func holdLikeThePipeline(
        for seconds: TimeInterval, held: DispatchSemaphore, done: DispatchSemaphore,
        change: @escaping ([String: Any]) -> [String: Any] = { $0 }
    ) {
        let path = lockPath
        let folder = folder!
        Thread.detachNewThread {
            let descriptor = open(path, O_RDWR | O_CREAT, 0o644)
            flock(descriptor, LOCK_EX)
            held.signal()
            let meta = Archive.read(folder)
            Thread.sleep(forTimeInterval: seconds)
            try? Archive.write(change(meta), in: folder)
            flock(descriptor, LOCK_UN)
            close(descriptor)
            done.signal()
        }
    }

    func testTheLockFileIsTheOneThePipelineUses() {
        XCTAssertEqual(MeetingLock.fileName, ".meeting.lock")
        XCTAssertEqual(MeetingFiles.meetingLock, MeetingLock.fileName)
    }

    func testAHeldLockDelaysTheWriteUntilItIsReleased() throws {
        let held = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        holdLikeThePipeline(for: 0.4, held: held, done: done)
        held.wait()
        let started = Date()
        try Archive.update(folder, wait: 5) { meta in
            var meta = meta
            meta["title"] = "Acme renewal"
            return meta
        }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.3)
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(Archive.read(folder)["title"] as? String, "Acme renewal")
    }

    func testAConcurrentWriterKeepsItsKeysAndTheAppKeepsItsOwn() throws {
        let held = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        holdLikeThePipeline(for: 0.3, held: held, done: done) { meta in
            var meta = meta
            meta["plugins_processed"] = "2026-12-04T10:00:00"
            meta["state"] = "transcribed"
            return meta
        }
        held.wait()
        let recording = MeetingMeta.Recording(
            duration: 90, microphoneDevices: ["Built-in Microphone [built-in]"], systemSources: [], incidents: [],
            insertedSilence: [:], screen: nil, hasNotes: false)
        try Archive.close(folder, recording: recording, wait: 5)
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        let meta = Archive.read(folder)
        XCTAssertEqual(meta["plugins_processed"] as? String, "2026-12-04T10:00:00")
        XCTAssertEqual(meta["duration_s"] as? Int, 90)
        XCTAssertEqual(meta["microphone"] as? [String], ["Built-in Microphone [built-in]"])
    }

    func testALockHeldPastTheWaitIsReportedAndNothingIsWritten() throws {
        let held = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        holdLikeThePipeline(for: 1, held: held, done: done)
        held.wait()
        let before = try Data(contentsOf: folder.appendingPathComponent(MeetingFiles.meta))
        XCTAssertThrowsError(try Archive.convertToNote(folder, duration: 3, wait: 0.2)) { error in
            XCTAssertTrue(error is MeetingLock.Busy)
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(MeetingFiles.meta)), before)
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
    }

    func testTheLockIsReleasedAfterAWriteAndAfterAFailure() throws {
        try Archive.update(folder, wait: 0) { $0 }
        XCTAssertThrowsError(try MeetingLock.holding(folder, wait: 0) { throw CocoaError(.fileWriteUnknown) })
        let descriptor = open(lockPath, O_RDWR)
        defer { close(descriptor) }
        XCTAssertEqual(flock(descriptor, LOCK_EX | LOCK_NB), 0)
        flock(descriptor, LOCK_UN)
    }

    func testAMissingFolderCannotBeLocked() {
        XCTAssertThrowsError(try MeetingLock.holding(folder.appendingPathComponent("missing")) {}) { error in
            XCTAssertTrue(error is MeetingLock.Unavailable)
        }
    }

    func testRewritingAFileOfTheMeetingGoesThroughTheLock() throws {
        let held = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        holdLikeThePipeline(for: 1, held: held, done: done)
        held.wait()
        XCTAssertThrowsError(try Archive.rewrite(Before.fileName, in: folder, wait: 0.1) { _ in Data("{}".utf8) })
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        try Archive.rewrite(Before.fileName, in: folder, wait: 1) {
            Before.withGoals($0, goals: [Goal(text: "Close the date", covered: false)])
        }
        let data = try Data(contentsOf: folder.appendingPathComponent(Before.fileName))
        let brief = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((brief["goals"] as? [[String: Any]])?.compactMap { $0["text"] as? String }, ["Close the date"])
    }

    func testWorkInTheBackgroundReturnsItsError() async {
        do {
            try await MeetingLock.inBackground { throw CocoaError(.fileWriteUnknown) }
            XCTFail("an error was expected")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteUnknown)
        }
        await assertNoThrow { try await MeetingLock.inBackground {} }
    }

    private func assertNoThrow(_ body: () async throws -> Void) async {
        do { try await body() } catch { XCTFail("unexpected error: \(error)") }
    }
}
