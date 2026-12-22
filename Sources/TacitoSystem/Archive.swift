import Foundation
import TacitoCore

public enum Archive {
    nonisolated(unsafe) public static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter
    }()

    public struct WriteFailure: LocalizedError {
        public let path: String
        public let code: Int32
        public var errorDescription: String? { L10n.text("I could not save meta.json") + " (\(code))" }
    }

    public struct DamagedMeta: LocalizedError {
        public var errorDescription: String? { L10n.text("I cannot read meta.json, so I left it as it was") }
    }

    public static func create(
        base: String, title: String, app: String?, event: [String: Any]?,
        kind: MeetingMeta.Kind = .meeting, now: Date = Date()
    ) throws -> URL {
        let folder = freeFolder(base: URL(fileURLWithPath: base), name: FolderNames.folder(date: now, title: title))
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try write(
            MeetingMeta.initial(title: title, app: app, event: event, kind: kind, start: iso.string(from: now)),
            in: folder)
        return folder
    }

    static func freeFolder(base: URL, name: String) -> URL {
        var candidate = base.appendingPathComponent(name)
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = base.appendingPathComponent(name + "-\(suffix)")
            suffix += 1
        }
        return candidate
    }

    public static func start(_ folder: URL) -> Date? {
        (read(folder)["start"] as? String).flatMap { iso.date(from: $0) }
    }

    public static func convertToNote(
        _ folder: URL, duration: Double, wait: TimeInterval = MeetingLock.defaultWait
    ) throws {
        let end = iso.string(from: Date())
        try update(folder, wait: wait) { MeetingMeta.asNote($0, duration: duration, end: end) }
    }

    public static func reassign(
        _ folder: URL, title: String, event: [String: Any]?, wait: TimeInterval = MeetingLock.defaultWait
    ) throws {
        try MeetingLock.holding(folder, wait: wait) {
            try write(MeetingMeta.reassigned(readToChange(folder), title: title, event: event), in: folder)
            let brief = MeetingFiles.url(Before.fileName, in: folder)
            if let cleared = Before.cleared(try? Data(contentsOf: brief)) {
                try cleared.write(to: brief, options: .atomic)
            }
        }
    }

    public static func rewrite(
        _ name: String, in folder: URL, wait: TimeInterval = MeetingLock.defaultWait, _ change: (Data?) -> Data?
    ) throws {
        try MeetingLock.holding(folder, wait: wait) {
            let url = MeetingFiles.url(name, in: folder)
            guard let data = change(try? Data(contentsOf: url)) else { return }
            try data.write(to: url, options: .atomic)
        }
    }

    public static func update(
        _ folder: URL, wait: TimeInterval = MeetingLock.defaultWait, _ change: ([String: Any]) -> [String: Any]
    ) throws {
        try MeetingLock.holding(folder, wait: wait) { try write(change(readToChange(folder)), in: folder) }
    }

    public static func read(_ folder: URL) -> [String: Any] {
        (try? readToChange(folder)) ?? [:]
    }

    static func readToChange(_ folder: URL) throws -> [String: Any] {
        let path = folder.appendingPathComponent(MeetingFiles.meta).path
        guard FileManager.default.fileExists(atPath: path) else { return [:] }
        guard let data = FileManager.default.contents(atPath: path),
            let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let upgraded = LegacyKeys.upgrade(.meta, object: meta) as? [String: Any]
        else { throw DamagedMeta() }
        return upgraded
    }

    public static func write(_ meta: [String: Any], in folder: URL) throws {
        var meta = meta
        if meta["version"] == nil { meta["version"] = LegacyKeys.metaVersion }
        let data = try JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys])
        let staging = folder.appendingPathComponent("meta.json.tmp")
        try data.write(to: staging)
        let destination = folder.appendingPathComponent(MeetingFiles.meta).path
        guard rename(staging.path, destination) == 0 else { throw WriteFailure(path: destination, code: errno) }
    }

    public static func close(
        _ folder: URL, recording: MeetingMeta.Recording, wait: TimeInterval = MeetingLock.defaultWait
    ) throws {
        var recording = recording
        recording.hasNotes = FileManager.default.fileExists(
            atPath: MeetingFiles.url(Notes.markdownFile, in: folder).path)
        let end = iso.string(from: Date())
        try update(folder, wait: wait) { MeetingMeta.closing($0, result: recording, end: end) }
    }
}
