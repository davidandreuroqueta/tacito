import TacitoCore

enum Samples {
    static let summaryAnswer = L10n.fixture(
        #"{"ok":true,"mode":"summary","question":null,"answer":"Decisions:\n- The first release has 12 features; the export feature is dropped.\n- The pilot starts on January 12 with 20 Globex testers.\nTasks:\n- Sam: send Alice the final feature list before Friday.\n- Bob: review the legal text of the terms of use.\nOpen questions:\n- Who bears the hosting fee?","at_s":2412,"time":"10:40","covered_until":2405,"seconds":14.2}"#
    )
    static let minuteAnswer = L10n.fixture(
        #"{"ok":true,"mode":"minute","question":null,"answer":"- Alice explains that with dark mode the design effort is small.\n- Bob asks for hosting to be itemized in the cost report.","at_s":1350,"time":"10:22","covered_until":1348,"seconds":8.9}"#
    )

    static let notes = L10n.fixture(
        "# Acme product committee\n## Mobile app launch\n- 12 features in scope, 2 still to validate\n- Alice: they want **dark mode** in the first release\n- [ ] Send final feature list to Alice\n- [x] Confirm status of ACME-12\n## Pilot\n- 20 testers, start Jan 12\n\n> **Where are we?** · 27:05\n> - The pilot starts on January 12 with 20 Globex testers.\n## Hosting\n- Ask who bears the fee"
    )

    static let summary = L10n.fixture(
        "## According to your notes\n- 12 features in scope, 2 still to validate.\n  - The export feature goes out and an offline mode comes in.\n- Alice: they want dark mode in the first release.\n- Pilot: 20 testers, start Jan 12.\n## Also\n- Bob asks to itemize hosting in the cost report.\n- Undecided: who bears the hosting fee.\n## Tasks\n- Sam: send Alice the final feature list (Fri Dec 4).\n- Bob: review the legal text of the terms of use."
    )

    static let brief = L10n.fixture(
        #"{"ok": true, "brief_md": "**With:** Alice Martin (Globex, Product) and Bob Chen (Acme, Finance).\n\n**Last time:** Nov 18\n- Mobile app launch with 12 features; 2 still to validate.\n- Globex asked for the usage report with its branding.\n\n**Suggested goal:** close the feature list.", "goals": [{"text": "Close the list of 12 features", "covered": true}, {"text": "Pilot date with 20 testers", "covered": true}, {"text": "Who pays for hosting", "covered": false}], "ai": true, "previous": [{"folder": "/missing/meeting", "date": "2026-11-18T10:00:00+01:00", "title": "Acme product committee"}, {"folder": "/missing/meeting2", "date": "2026-11-04T10:00:00+01:00", "title": "Globex: mobile app launch"}], "open_tasks": [{"text": "Send Alice the feature list for the mobile app launch", "owner": "Sam", "date": "2026-11-18", "title": "Acme product committee", "folder": "/missing/meeting"}, {"text": "Confirm who pays for hosting", "owner": "Alice", "date": "2026-11-18", "title": "Acme product committee", "folder": "/missing/meeting"}]}"#
    )

    static let summaryJSON = L10n.fixture(
        #"{"template": "client", "sections": [{"title": "Agreements", "points": [{"text": "12 features in scope, 2 still to validate.", "author": "notes", "at_s": 242}, {"text": "The export feature goes out and an offline mode comes in.", "author": "ai", "at_s": 760}, {"text": "Alice: they want dark mode in the first release.", "author": "notes", "at_s": 390}, {"text": "Globex wants the usage report to carry its branding.", "author": "ai", "at_s": 552}]}, {"title": "Pilot", "points": [{"text": "Pilot: 20 testers, start Jan 12.", "author": "notes", "at_s": 1510}, {"text": "Bob asks to itemize hosting in the cost report.", "author": "ai", "at_s": 2222}, {"text": "Undecided: who bears the hosting fee.", "author": "ai", "at_s": null}]}], "tasks": [{"id": 1, "text": "Send Alice the final feature list", "owner": "Sam", "due": "2026-12-04", "at_s": 920, "done": false, "links": {}}, {"id": 2, "text": "Review the legal text of the terms of use", "owner": "Bob", "due": null, "at_s": 1908, "done": false, "links": {"linear": {"ref": "ACME-12", "url": "https://linear.app/example/issue/ACME-12"}}}, {"id": 3, "text": "Prepare the pilot environment for 20 testers", "owner": "Dan", "due": "2027-01-12", "at_s": 1625, "done": false, "links": {}}, {"id": 4, "text": "Confirm status of ACME-12", "owner": "Sam", "due": null, "at_s": null, "done": true, "links": {}}], "untouched_goals": ["Who pays for hosting"]}"#
    )

    static let email = L10n.fixture(
        "Subject: Acme product committee: summary and next steps\n\nHi Alice, Bob:\n\nThanks for today's meeting. Here is what we closed:\n\n- The first release has 12 features, dark mode among them.\n- The pilot starts on January 12 with 20 testers.\n\nOn my side, on Friday I will send you the final feature list. Bob, the legal text of the terms of use is yours.\n\nWe still need to decide who bears the hosting. Shall we look at it on Thursday?\n\nBest,\nSam\n"
    )

    static let segments: [Segment] = [
        Segment(
            speaker: "others", start: 2148, end: 2160,
            text: L10n.fixture(
                "For us dark mode is a condition. What we have not closed is hosting, because the provider charges us per server."
            )),
        Segment(
            speaker: "me", start: 2170, end: 2185,
            text: L10n.fixture(
                "Right. So the question is who bears that hosting fee: the end client, Globex, or is it inside Acme's price."
            )),
        Segment(
            speaker: "others", start: 2191, end: 2200,
            text: L10n.fixture("I would put it in the price, but I need to check with finance before saying yes.")),
        Segment(
            speaker: "others", start: 2222, end: 2240,
            text: L10n.fixture(
                "From finance: if it is in the price it has to be itemized in the cost report. We cannot hide it."
            )),
        Segment(
            speaker: "me", start: 2260, end: 2270,
            text: L10n.fixture(
                "We list the license and the hosting separately; the price sheet already has both figures.")),
        Segment(
            speaker: "others", start: 2395, end: 2400,
            text: L10n.fixture("Perfect. Can you show us how it would look in the PDF?")),
    ]

    static let panel = L10n.fixture(
        #"{"decisions": [{"text": "The first release has 12 features; the export feature is dropped.", "at_s": 760}, {"text": "The pilot starts on January 12 with 20 Globex testers.", "at_s": 1625}], "tasks": [{"text": "Send Alice the final feature list", "owner": "Sam", "at_s": 920}, {"text": "Review the legal text of the terms of use", "owner": "Bob", "at_s": 1908}], "questions": [{"text": "Who bears the hosting fee?", "at_s": 2170}], "covered_until": 2348.0}"#
    )

    static let cards = L10n.fixture(
        #"[{"plugin": "issue-keys", "event": "live.segments", "id": "ACME-12", "title": "ACME-12", "subtitle": "Mentioned by others", "fields": [], "url": "https://example.test/issues/ACME-12", "state": "ok", "at_s": 760.0}, {"plugin": "issue-keys", "event": "live.segments", "id": "ACME-31", "title": "ACME-31", "subtitle": "Mentioned by me", "fields": [], "url": null, "state": "ok", "at_s": 1350.0}, {"plugin": "issue-keys", "event": "live.segments", "id": "ACME-48", "title": null, "subtitle": null, "fields": [], "url": null, "state": "pending", "at_s": 1720.0}]"#
    )

    static let processedCards = L10n.fixture(
        #"[{"plugin": "issue-keys", "event": "meeting.processed", "id": "ACME-12", "title": "ACME-12", "subtitle": "Mentioned 3 times", "fields": [], "url": "https://example.test/issues/ACME-12", "state": "ok", "at_s": 760.0}]"#
    )
}
