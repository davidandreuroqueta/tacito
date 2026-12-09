import XCTest

@testable import TacitoSystem

final class LogFileTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    func testRotatesOnceTheFileReachesItsCap() throws {
        let path = directory.appendingPathComponent("tacito.log").path
        let file = LogFile(path: path, maxBytes: 10)
        file.append("0123456789\n")
        file.append("after\n")
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "after\n")
        XCTAssertEqual(try String(contentsOfFile: file.rotatedPath, encoding: .utf8), "0123456789\n")
    }

    func testKeepsOnlyOneRotatedFile() throws {
        let path = directory.appendingPathComponent("tacito.log").path
        let file = LogFile(path: path, maxBytes: 5)
        for line in ["aaaaa\n", "bbbbb\n", "ccccc\n"] { file.append(line) }
        XCTAssertEqual(try String(contentsOfFile: file.rotatedPath, encoding: .utf8), "bbbbb\n")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
    }

    func testTheLogStaysClosedUntilTheAppOpensIt() {
        Log.write("tests: this line goes nowhere")
        XCTAssertFalse(Log.isOpen)
    }

    func testASinkWritesNothingBeforeItIsOpened() throws {
        let path = directory.appendingPathComponent("tacito.log").path
        let sink = LogSink()
        sink.write("dropped")
        sink.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func testFlushWaitsForTheLinesAlreadyWritten() throws {
        let path = directory.appendingPathComponent("tacito.log").path
        let sink = LogSink()
        sink.open(LogFile(path: path, maxBytes: 1_000))
        sink.write("quit: last line")
        sink.flush()
        XCTAssertTrue(try String(contentsOfFile: path, encoding: .utf8).hasSuffix(" quit: last line\n"))
    }
}
