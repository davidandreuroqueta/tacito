import XCTest

final class CodeLimitsTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    private static let maxLines = 200
    private static let dataTables: Set<String> = ["TacitoCore/LegacyKeys.swift"]

    private static func lineCounts() throws -> [String: Int] {
        let walker = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        var counts: [String: Int] = [:]
        for case let file as URL in walker?.allObjects ?? [] where file.pathExtension == "swift" {
            let relative = String(file.standardizedFileURL.path.dropFirst(sources.standardizedFileURL.path.count + 1))
            let text = try String(contentsOf: file, encoding: .utf8)
            counts[relative] = text.split(separator: "\n", omittingEmptySubsequences: false).count - 1
        }
        return counts
    }

    func testEverySourceFileStaysWithinTwoHundredLines() throws {
        let long = try Self.lineCounts().filter { $0.value > Self.maxLines && !Self.dataTables.contains($0.key) }
        XCTAssertEqual(long, [:])
    }

    func testTheExemptDataTablesStillExist() throws {
        let counts = try Self.lineCounts()
        XCTAssertFalse(counts.isEmpty)
        XCTAssertEqual(Self.dataTables.filter { counts[$0] == nil }, [])
    }
}
