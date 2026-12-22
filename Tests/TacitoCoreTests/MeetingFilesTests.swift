import XCTest

@testable import TacitoCore

final class MeetingFilesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tacito-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func touch(_ name: String) throws {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
    }

    private func name(_ file: String) -> String {
        let base = folder.standardizedFileURL.path + "/"
        return String(MeetingFiles.url(file, in: folder).standardizedFileURL.path.dropFirst(base.count))
    }

    func testUrlPrefersNewThenLegacy() throws {
        XCTAssertEqual(name(MeetingFiles.summary), "summary.json")
        try touch("resumen.json")
        XCTAssertEqual(name(MeetingFiles.summary), "resumen.json")
        try touch("summary.json")
        XCTAssertEqual(name(MeetingFiles.summary), "summary.json")
        XCTAssertEqual(name(MeetingFiles.meta), "meta.json")
    }

    func testUrlInsideLegacyFolders() throws {
        XCTAssertEqual(name("live/state.json"), "live/state.json")
        try touch("vivo/estado.json")
        XCTAssertEqual(name("live/state.json"), "vivo/estado.json")
        XCTAssertEqual(name("live/cards.json"), "vivo/cards.json")
        XCTAssertEqual(name(MeetingFiles.liveDirectory), "vivo")
        XCTAssertEqual(name(MeetingFiles.screenshots), "screenshots")
        try touch("capturas/001.png")
        XCTAssertEqual(name(MeetingFiles.screenshots), "capturas")
    }

    func testAudioCandidatesIncludeLegacyTrackNames() {
        XCTAssertEqual(
            MeetingFiles.audioCandidates(track: "others"),
            [
                "others.recovered.m4a", "others.recovered.wav", "others.m4a", "others.wav",
                "otros.recuperado.m4a", "otros.recuperado.wav", "otros.m4a", "otros.wav",
            ])
        XCTAssertEqual(MeetingFiles.audioCandidates(track: "otros"), MeetingFiles.audioCandidates(track: "others"))
        XCTAssertEqual(MeetingFiles.audioCandidates(track: "sala").first, "room.recovered.m4a")
        XCTAssertEqual(MeetingFiles.audioCandidates(track: "me").last, "yo.wav")
    }

    func testVoiceAudioIsFoundUnderNewAndLegacyNames() {
        XCTAssertEqual(
            Voices.audio(track: "otros", files: ["yo.m4a", "otros.m4a", "otros.recuperado.m4a"]), "otros.recuperado.m4a"
        )
        XCTAssertEqual(Voices.audio(track: "otros", files: ["me.m4a", "others.m4a"]), "others.m4a")
        XCTAssertEqual(Voices.audio(track: "others", files: ["otros.wav"]), "otros.wav")
        XCTAssertEqual(Voices.audio(track: "others", files: ["others.wav", "otros.recuperado.wav"]), "others.wav")
        XCTAssertEqual(Voices.audio(track: "sala", files: ["sala.wav"]), "sala.wav")
        XCTAssertEqual(Voices.audio(track: "room", files: ["room.m4a"]), "room.m4a")
        XCTAssertNil(Voices.audio(track: "otros", files: ["yo.m4a", "me.m4a"]))
        XCTAssertEqual(After.audio(files: ["others.m4a"]), "others.m4a")
        XCTAssertEqual(After.audio(files: ["otros.m4a"]), "otros.m4a")
    }

    func testCleanupTreatsLegacyNamesAsOwn() {
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "yo.wav", "otros.wav", "pantalla.mp4", "vivo"], hasNotes: false),
            .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "me.wav", "others.wav", "screen.mp4", "live"], hasNotes: false),
            .deleteFolder)
        XCTAssertEqual(
            Notes.cleanup(
                files: ["meta.json", "me.wav", "others.wav", "screen.mp4", "live", "notas.md", "screenshots"],
                hasNotes: true),
            .removeMedia(["me.wav", "others.wav", "screen.mp4", "live"]))
        XCTAssertEqual(
            Notes.cleanup(
                files: ["meta.json", "yo.wav", "otros.wav", "pantalla.mp4", "vivo", "notas.md", "capturas"],
                hasNotes: true),
            .removeMedia(["yo.wav", "otros.wav", "pantalla.mp4", "vivo"]))
    }

    func testADiscardedRecordingNeverKeepsItsAudio() {
        for hasNotes in [true, false] {
            XCTAssertEqual(
                Notes.cleanup(files: ["meta.json", "me.wav", "live", "contract.pdf"], hasNotes: hasNotes),
                .removeMedia(["me.wav", "live"]))
        }
    }

    func testFilesOfTheFinderDoNotKeepAFolder() {
        XCTAssertEqual(
            Notes.cleanup(files: ["meta.json", "me.wav", "others.wav", ".DS_Store"], hasNotes: false), .deleteFolder)
        XCTAssertTrue(Notes.holdsOnlyANote(files: ["meta.json", "notes.md", ".DS_Store"]))
    }

    func testCleanupTreatsTemporariesOfOwnFilesAsOwn() {
        for temporary in [
            "meta.json.tmp", "meta.json.4242.tmp", "brief.json.4242.tmp", "brief.json.tmp", MeetingFiles.meetingLock,
        ] {
            XCTAssertEqual(
                Notes.cleanup(files: ["meta.json", "me.wav", "others.wav", temporary], hasNotes: false),
                .deleteFolder, temporary)
            XCTAssertEqual(
                Notes.cleanup(files: ["meta.json", "me.wav", "notas.md", temporary], hasNotes: true),
                .removeMedia(["me.wav"]), temporary)
            XCTAssertTrue(
                Notes.holdsOnlyANote(files: ["meta.json", "notas.md", "notas.json", "screenshots", temporary]),
                temporary)
        }
        for foreign in ["informe.tmp", "meta.json.tmp.bak", "contrato.pdf.4242.tmp", "meta.json.x1.tmp", ".tmp"] {
            XCTAssertEqual(
                Notes.cleanup(files: ["meta.json", "me.wav", foreign], hasNotes: false), .removeMedia(["me.wav"]),
                foreign)
            XCTAssertFalse(Notes.holdsOnlyANote(files: ["meta.json", foreign]), foreign)
        }
    }

    func testAFolderWithAudioIsNotOnlyANote() {
        XCTAssertTrue(Notes.holdsOnlyANote(files: ["meta.json", "notas.md", "notas.json", "capturas"]))
        XCTAssertTrue(Notes.holdsOnlyANote(files: ["meta.json", "notes.md", "notes.json", "screenshots"]))
        XCTAssertFalse(Notes.holdsOnlyANote(files: ["meta.json", "notas.md", "me.wav"]))
        XCTAssertFalse(Notes.holdsOnlyANote(files: ["meta.json", "notas.md", "brief.json"]))
    }

    func testScreenshotNamesFollowTheFolderInUse() {
        XCTAssertEqual(Notes.nextScreenshot(existing: [], folder: "screenshots"), "screenshots/001.png")
        XCTAssertEqual(
            Notes.nextScreenshot(existing: ["001.png", "007.png", "auto", ".DS_Store"], folder: "capturas"),
            "capturas/008.png")
    }

    func testScreenshotLinksOfBothFoldersAreRecognised() throws {
        let pattern = try NSRegularExpression(pattern: Notes.screenshotLinkPattern)
        func link(_ text: String) -> String? {
            let nsText = text as NSString
            return pattern.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)).map {
                nsText.substring(with: $0.range(at: 1))
            }
        }
        XCTAssertEqual(link("see ![](screenshots/001.png) here"), "screenshots/001.png")
        XCTAssertEqual(link("![shot](capturas/007.png)"), "capturas/007.png")
        XCTAssertNil(link("![](https://example.com/a.png)"))
    }
}
