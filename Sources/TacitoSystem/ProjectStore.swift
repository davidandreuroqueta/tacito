import Foundation
import TacitoCore

public enum ProjectStore {
    public struct EmptyName: LocalizedError {
        public var errorDescription: String? { L10n.text("The project needs a name") }
    }

    public static func history(base: URL, excluding folder: URL? = nil) -> [ProjectSample] {
        let skipped = folder?.standardizedFileURL.path
        let folders =
            (try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return folders.compactMap { candidate in
            guard candidate.standardizedFileURL.path != skipped,
                (try? candidate.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { return nil }
            return MeetingProject.sample(Archive.read(candidate))
        }
    }

    public static func known(base: URL) -> [String] {
        ProjectList.read(try? Data(contentsOf: base.appendingPathComponent(ProjectList.fileName)))
    }

    public static func names(base: URL) -> [String] {
        ProjectGuess.names(history: history(base: base), known: known(base: base))
    }

    @discardableResult
    public static func add(_ name: String, base: URL) throws -> String {
        let url = base.appendingPathComponent(ProjectList.fileName)
        let clean = MeetingProject.name(name) ?? ""
        let existing = names(base: base).first { $0.caseInsensitiveCompare(clean) == .orderedSame }
        guard let added = ProjectList.adding(existing ?? name, to: try? Data(contentsOf: url)) else {
            throw EmptyName()
        }
        try added.data.write(to: url, options: .atomic)
        return added.name
    }

    public static func guess(folder: URL, base: URL, me: [String]) -> ProjectGuess {
        let meta = Archive.read(folder)
        let event = meta["event"] as? [String: Any]
        return ProjectGuess.make(
            title: meta["title"] as? String ?? "", participants: meta["participants"] as? [String] ?? [],
            series: event?["id"] as? String, history: history(base: base, excluding: folder), known: known(base: base),
            me: me)
    }

    public static func assign(
        _ decision: ProjectDecision, to folder: URL, wait: TimeInterval = MeetingLock.defaultWait
    ) throws {
        try Archive.update(folder, wait: wait) { MeetingProject.assigned($0, decision) }
    }
}
