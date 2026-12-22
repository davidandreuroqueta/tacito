import Foundation
import XCTest

@testable import TacitoSystem

final class PrivateFilesTests: XCTestCase {
    func testOnlyTheUserCanReadWhatTheAppCreates() throws {
        let before = umask(0o022)
        defer { umask(before) }
        PrivateFiles.becomeTheDefault()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("private-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("agenda.json")
        try Data("{}".utf8).write(to: file, options: .atomic)
        XCTAssertEqual(try mode(folder), 0o700)
        XCTAssertEqual(try mode(file), 0o600)
    }

    private func mode(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
}
