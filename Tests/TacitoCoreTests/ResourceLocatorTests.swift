import XCTest

@testable import TacitoCore

final class ResourceLocatorTests: XCTestCase {
    private func makeTree() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("locator-\(UUID().uuidString)")
        let resources = root.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".build/arm64/debug"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("icon".utf8).write(to: resources.appendingPathComponent("AppIcon.icns"))
        return root
    }

    func testFindsTheResourceFromABinaryDeepInsideTheTree() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let binary = root.appendingPathComponent(".build/arm64/debug/Tacito")
        let found = ResourceLocator.sourceTreeResource(named: "AppIcon.icns", from: binary)
        XCTAssertEqual(found?.standardizedFileURL.lastPathComponent, "AppIcon.icns")
        XCTAssertEqual(found?.deletingLastPathComponent().lastPathComponent, "Resources")
    }

    func testReturnsNilWhenNoAncestorHasIt() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let binary = root.appendingPathComponent(".build/arm64/debug/Tacito")
        XCTAssertNil(ResourceLocator.sourceTreeResource(named: "Missing.icns", from: binary))
    }
}
