import XCTest

@testable import TacitoCore

final class ConnectionsTests: XCTestCase {
    private let output = #"""
        {"ok": true, "clients": [
          {"id": "claude-code", "configured": true, "config_path": "/home/.claude.json", "connected": true,
           "name": "claude-code", "version": "2.1.0", "first_seen": "2026-12-01T10:00:00+01:00",
           "last_seen": "2026-12-11T21:00:00+01:00", "sessions": 14, "calls": 52},
          {"id": "codex", "configured": true, "config_path": null, "connected": true, "name": "codex-mcp-client",
           "version": null, "first_seen": null, "last_seen": "2026-12-12T09:30:00.250+01:00", "sessions": 1, "calls": 2},
          {"id": "cursor", "configured": false, "config_path": null, "connected": false, "name": null, "version": null,
           "first_seen": null, "last_seen": null, "sessions": 0, "calls": 0},
          {"id": "devin", "configured": null, "connected": false},
          {"configured": true},
          "broken"],
         "unknown": [{"name": "zed", "version": "1", "first_seen": null, "last_seen": "2026-12-10T08:00:00Z",
                      "sessions": 2, "calls": 3}]}
        """#

    private func response() throws -> ConnectionsResponse {
        try PipelineCommand.parse(ConnectionsResponse.self, output: oneLine(output), code: 0).get()
    }

    func testTheResponseDecodesAndSkipsBrokenItems() throws {
        let decoded = try response()
        XCTAssertEqual(decoded.clients.map(\.id), ["claude-code", "codex", "cursor", "devin"])
        XCTAssertEqual(decoded.clients[0].configPath, "/home/.claude.json")
        XCTAssertEqual(decoded.clients[0].calls, 52)
        XCTAssertEqual(decoded.unknown.map(\.id), ["zed"])
        XCTAssertTrue(decoded.unknown[0].connected)
        XCTAssertEqual(Connections.arguments, ["connections"])
    }

    func testStates() throws {
        let decoded = try response()
        XCTAssertEqual(decoded.clients.map(\.state), [.connected, .connected, .notConfigured, .unknown])
        XCTAssertEqual(AIConnection(id: "x", configured: true, connected: false).state, .configured)
    }

    func testConnectedClientsAreSortedByLastUseAndDatesParse() throws {
        let decoded = try response()
        XCTAssertEqual(Connections.connected(decoded.clients).map(\.id), ["codex", "claude-code"])
        XCTAssertNotNil(Connections.date("2026-12-12T09:30:00.250+01:00"))
        XCTAssertNotNil(Connections.date("2026-12-10T08:00:00Z"))
        XCTAssertNil(Connections.date("yesterday"))
    }

    func testActiveMeansUsedInTheLastTenMinutes() throws {
        let seen = try XCTUnwrap(Connections.date("2026-12-11T21:00:00+01:00"))
        let client = AIConnection(
            id: "claude-code", configured: true, connected: true, lastSeen: "2026-12-11T21:00:00+01:00")
        XCTAssertTrue(Connections.active(client, now: seen.addingTimeInterval(599)))
        XCTAssertFalse(Connections.active(client, now: seen.addingTimeInterval(601)))
        XCTAssertFalse(Connections.active(AIConnection(id: "x", configured: nil, connected: false), now: seen))
    }
}
