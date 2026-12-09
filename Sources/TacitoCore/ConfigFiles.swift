import Foundation

public enum ConfigFiles {
    public static var directory: String { NSString(string: "~/.config/tacito").expandingTildeInPath }
    public static var legacyDirectory: String { NSString(string: LegacyConfig.directory).expandingTildeInPath }

    public static func path(_ name: String) -> String { (directory as NSString).appendingPathComponent(name) }

    public static func legacyPath(_ name: String) -> String {
        (legacyDirectory as NSString).appendingPathComponent(MeetingFiles.legacyNames[name] ?? name)
    }

    public static func readable(
        _ path: String, legacy: String,
        exists: (String) -> Bool = FileManager.default.fileExists
    ) -> String {
        !exists(path) && exists(legacy) ? legacy : path
    }
}
