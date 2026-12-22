import Foundation

public enum MeetingFiles {
    public static let meta = "meta.json"
    public static let meetingLock = ".meeting.lock"
    public static let transcriptMarkdown = "transcript.md"
    public static let summary = "summary.json"
    public static let notes = "notes.json"
    public static let notesMarkdown = "notes.md"
    public static let voices = "voices.json"
    public static let summaryMarkdown = "summary.md"
    public static let email = "email.md"
    public static let brief = "brief.json"
    public static let pipelineLog = "pipeline.log"
    public static let screenshots = "screenshots"
    public static let liveDirectory = "live"
    public static let finderSettings = ".DS_Store"
    public static let screenVideo = "screen.mp4"
    public static let tracks = ["me", "others", "room"]

    public static let legacyNames: [String: String] = [
        "summary.json": "resumen.json",
        "notes.json": "notas.json",
        "voices.json": "voces.json",
        "live": "vivo",
        "live/state.json": "vivo/estado.json",
        "live/segments.jsonl": "vivo/tramos.jsonl",
        "live/answers.jsonl": "vivo/respuestas.jsonl",
        "live/mentions.jsonl": "vivo/menciones.jsonl",
        "summary.md": "resumen.md",
        "email.md": "correo.md",
        "notes.md": "notas.md",
        "me.wav": "yo.wav",
        "me.m4a": "yo.m4a",
        "me.recovered.wav": "yo.recuperado.wav",
        "me.recovered.m4a": "yo.recuperado.m4a",
        "others.wav": "otros.wav",
        "others.m4a": "otros.m4a",
        "others.recovered.wav": "otros.recuperado.wav",
        "others.recovered.m4a": "otros.recuperado.m4a",
        "room.wav": "sala.wav",
        "room.m4a": "sala.m4a",
        "room.recovered.wav": "sala.recuperado.wav",
        "room.recovered.m4a": "sala.recuperado.m4a",
        "screen.mp4": "pantalla.mp4",
        "screenshots": "capturas",
        "index.sqlite": "indice.sqlite",
        "INDEX.md": "INDICE.md",
        "today-agenda.json": "agenda-hoy.json",
    ]

    public static func url(_ name: String, in folder: URL) -> URL {
        var found = folder
        var walked = ""
        for part in name.split(separator: "/").map(String.init) {
            walked = walked.isEmpty ? part : "\(walked)/\(part)"
            let current = found.appendingPathComponent(part)
            let legacyName = legacyNames[walked].map { ($0 as NSString).lastPathComponent } ?? part
            let legacy = found.appendingPathComponent(legacyName)
            let files = FileManager.default
            found = !files.fileExists(atPath: current.path) && files.fileExists(atPath: legacy.path) ? legacy : current
        }
        return found
    }

    public static func wav(track: String) -> String { "\(track).wav" }

    public static func currentTrack(_ track: String) -> String {
        tracks.first { legacyNames[wav(track: $0)] == wav(track: track) } ?? track
    }

    public static func audioCandidates(track: String) -> [String] {
        let name = currentTrack(track)
        let current = ["\(name).recovered.m4a", "\(name).recovered.wav", "\(name).m4a", "\(name).wav"]
        return current + current.compactMap { legacyNames[$0] }
    }

    private static func withLegacy(_ names: [String]) -> [String] { names + names.compactMap { legacyNames[$0] } }

    public static let ownMediaFiles: [String] = withLegacy([
        wav(track: "me"), wav(track: "others"), screenVideo, liveDirectory,
    ])

    public static let ownRecordingFiles = Set(ownMediaFiles + [meta, pipelineLog, brief])

    public static let ownNoteFiles = Set(withLegacy([notesMarkdown, notes, screenshots]))

    public static func isOwnTemporary(_ name: String) -> Bool {
        if name == meetingLock { return true }
        let suffix = ".tmp"
        guard name.hasSuffix(suffix) else { return false }
        var base = String(name.dropLast(suffix.count))
        if let dot = base.lastIndex(of: "."), base[base.index(after: dot)...].allSatisfy(\.isNumber),
            base.index(after: dot) != base.endIndex
        {
            base = String(base[..<dot])
        }
        return ownRecordingFiles.contains(base) || ownNoteFiles.contains(base)
    }
}
