import Foundation

public enum ResourceLocator {
    public static func sourceTreeResource(named name: String, from start: URL, fileManager: FileManager = .default)
        -> URL?
    {
        var directory = start.hasDirectoryPath ? start : start.deletingLastPathComponent()
        for _ in 0..<12 {
            let candidate = directory.appendingPathComponent("Resources").appendingPathComponent(name)
            if fileManager.fileExists(atPath: candidate.path) { return candidate }
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path { return nil }
            directory = parent
        }
        return nil
    }
}
