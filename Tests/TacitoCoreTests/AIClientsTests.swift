import XCTest

@testable import TacitoCore

final class AIClientsTests: XCTestCase {
    private let python = "/Users/you/tacito/pipeline/.venv/bin/python"

    private func client(_ id: String, python: String? = nil) throws -> AIClient {
        try XCTUnwrap(AIClients.all(python: python ?? self.python).first { $0.id == id })
    }

    func testIdsAreUniqueAndClaudeCodeComesFirst() {
        let ids = AIClients.all(python: python).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(ids.first, "claude-code")
        XCTAssertEqual(ids.last, "other")
    }

    func testServerRunsThePipelineModule() {
        XCTAssertEqual(AIClients.arguments(), ["-I", "-m", "tacito", "mcp"])
    }

    func testClaudeCodeCommandUsesTheInstalledPython() throws {
        XCTAssertEqual(
            try client("claude-code").snippet,
            "claude mcp add --scope user tacito -- /Users/you/tacito/pipeline/.venv/bin/python -I -m tacito mcp")
    }

    func testPathsWithSpacesAreQuotedForTheShell() throws {
        let aiClient = try client("codex", python: "/Users/you/My Code/it's/python")
        XCTAssertEqual(
            aiClient.snippet, #"codex mcp add tacito -- '/Users/you/My Code/it'\''s/python' -I -m tacito mcp"#)
    }

    func testCommandsKeepTheSeparatorBeforeTheInterpreter() throws {
        let tail = "-- /Users/you/tacito/pipeline/.venv/bin/python -I -m tacito mcp"
        XCTAssertEqual(try client("opencode").snippet, "opencode mcp add tacito --global " + tail)
        XCTAssertEqual(try client("devin").snippet, "devin mcp add -s user tacito " + tail)
    }

    func testVSCodeCommandCarriesTheServerAsQuotedJSON() throws {
        let snippet = try client("vscode").snippet
        XCTAssertTrue(snippet.hasPrefix("code --add-mcp '{"))
        let json = String(snippet.dropFirst("code --add-mcp '".count).dropLast())
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["name"] as? String, "tacito")
        XCTAssertEqual(object["type"] as? String, "stdio")
        XCTAssertEqual(object["command"] as? String, python)
        XCTAssertEqual(object["args"] as? [String], ["-I", "-m", "tacito", "mcp"])
    }

    func testConfigSnippetsAreValidJSONWithTheServer() throws {
        for aiClient in AIClients.all(python: python) where aiClient.kind == .config {
            let object = try JSONSerialization.jsonObject(with: Data(aiClient.snippet.utf8)) as? [String: Any]
            let servers =
                (object?["mcpServers"] ?? object?["servers"] ?? object?["mcp"]) as? [String: [String: Any]]
            let tacito = try XCTUnwrap(servers?["tacito"], aiClient.id)
            let command = tacito["command"]
            if let parts = command as? [String] {
                XCTAssertEqual(parts, [python, "-I", "-m", "tacito", "mcp"], aiClient.id)
            } else {
                XCTAssertEqual(command as? String, python, aiClient.id)
                XCTAssertEqual(tacito["args"] as? [String], ["-I", "-m", "tacito", "mcp"], aiClient.id)
            }
            XCTAssertFalse(aiClient.snippet.contains(#"\/"#), aiClient.id)
        }
    }

    func testEveryNamedClientShipsItsLogoAsPlainSVG() throws {
        for aiClient in AIClients.all(python: python) where aiClient.id != "other" {
            let url = try XCTUnwrap(AIClients.logo(aiClient.id), aiClient.id)
            let svg = try String(contentsOf: url, encoding: .utf8).lowercased()
            XCTAssertTrue(svg.contains("<svg"), aiClient.id)
            for forbidden in ["<script", "<foreignobject", "<image", "href=\"http", "@import", "<metadata"] {
                XCTAssertFalse(svg.contains(forbidden), "\(aiClient.id): \(forbidden)")
            }
        }
        XCTAssertNil(AIClients.logo("other"))
    }

    func testConfigClientsSayWhereTheFileIs() {
        for aiClient in AIClients.all(python: python) where aiClient.kind == .config && aiClient.id != "other" {
            XCTAssertTrue(aiClient.location?.hasPrefix("~/") ?? false, aiClient.id)
        }
    }
}
