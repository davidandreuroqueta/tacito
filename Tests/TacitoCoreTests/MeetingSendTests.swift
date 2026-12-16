import XCTest

@testable import TacitoCore

final class MeetingSendTests: XCTestCase {
    private let listed =
        #"{"ok": true, "sdk": true, "invalid": [], "plugins": [{"name": "sharepoint", "version": "1", "description": "", "status": "enabled", "hash": "h", "scopes": [], "servers": [], "hooks": [{"event": "meeting.send", "index": 0, "kind": "command", "label": "SharePoint", "command": "x"}], "user_config": [], "last_error": null}, {"name": "archive", "version": "1", "description": "", "status": "disabled", "hash": "h", "scopes": [], "servers": [], "hooks": [{"event": "meeting.send", "index": 0, "kind": "command", "label": "Archive", "command": "x"}], "user_config": [], "last_error": null}, {"name": "crm", "version": "1", "description": "", "status": "enabled", "hash": "h", "scopes": [], "servers": [], "hooks": [{"event": "meeting.send", "index": 2, "kind": "command", "label": "", "command": "x"}, {"event": "task.send", "index": 0, "kind": "command", "label": "CRM", "command": "x"}], "user_config": [], "last_error": null}]}"#

    func testActionsComeFromEnabledPluginsSortedByLabel() throws {
        let response = try PipelineCommand.parse(PluginsResponse.self, output: listed, code: 0).get()
        XCTAssertEqual(
            Plugins.meetingActions(response.plugins),
            [
                MeetingSendAction(plugin: "crm", hook: 2, label: "crm"),
                MeetingSendAction(plugin: "sharepoint", hook: 0, label: "SharePoint"),
            ])
    }

    func testArgumentsAndKeys() {
        let action = MeetingSendAction(plugin: "sharepoint", hook: 1, label: "SharePoint")
        XCTAssertEqual(
            Plugins.meetingSendArguments(folder: "/m", action: action),
            ["send", "/m", "--plugin", "sharepoint", "--hook", "1"])
        XCTAssertEqual(action.key, "meeting-send-sharepoint-1")
        XCTAssertNotEqual(action.key, TaskSendAction(plugin: "sharepoint", hook: 1, label: "x").key)
    }

    func testNotificationIdentifierRoundTrip() {
        let action = MeetingSendAction(plugin: "share:point", hook: 3, label: "SharePoint")
        XCTAssertEqual(action.notificationIdentifier, "SEND_MEETING:3:share:point")
        let parsed = MeetingSendAction.fromNotification(action.notificationIdentifier)
        XCTAssertEqual(parsed?.plugin, "share:point")
        XCTAssertEqual(parsed?.hook, 3)
        XCTAssertNil(MeetingSendAction.fromNotification("RECORD"))
        XCTAssertNil(MeetingSendAction.fromNotification("SEND_MEETING:x:p"))
        XCTAssertNil(MeetingSendAction.fromNotification("SEND_MEETING:1:"))
    }

    func testSendsAreReadFromMeta() {
        let meta = Data(
            #"{"title": "Weekly", "sends": {"sharepoint": {"hook": 0, "state": "sent", "at": "2030-01-02T10:00:00+01:00", "detail": "alice/2030-01/Weekly.md"}, "archive": {"state": "error", "error": "the folder is missing"}, "crm": {"state": "pending"}, "odd": {"state": "lost"}, "bad": 3}}"#
                .utf8)
        XCTAssertEqual(
            MeetingSends.read(meta: meta),
            [
                "sharepoint": MeetingSend(
                    state: .sent, at: "2030-01-02T10:00:00+01:00", detail: "alice/2030-01/Weekly.md"),
                "archive": MeetingSend(state: .error, error: "the folder is missing"),
                "crm": MeetingSend(state: .pending),
            ])
        XCTAssertEqual(MeetingSends.read(meta: Data(#"{"title": "x"}"#.utf8)), [:])
        XCTAssertEqual(MeetingSends.read(meta: Data("not json".utf8)), [:])
    }

    func testResponseParsing() throws {
        let ok = #"{"ok": true, "plugin": "sharepoint", "hook": 0, "state": "sent", "at": "t", "detail": "a/b.md"}"#
        let response = try PipelineCommand.parse(MeetingSendResponse.self, output: ok, code: 0).get()
        XCTAssertEqual(response.send, MeetingSend(state: .sent, at: "t", detail: "a/b.md"))
        let pending = #"{"ok": true, "plugin": "sharepoint", "hook": 0, "state": "pending", "at": "t"}"#
        XCTAssertEqual(
            try PipelineCommand.parse(MeetingSendResponse.self, output: pending, code: 0).get().state, .pending)
        let bad =
            #"{"ok": false, "plugin": "sharepoint", "hook": 0, "state": "error", "error": "the folder is missing"}"#
        XCTAssertEqual(
            PipelineCommand.parse(MeetingSendResponse.self, output: bad, code: 1),
            .failure(CommandFailure("the folder is missing")))
    }
}
