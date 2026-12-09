import Foundation

public enum Notes {
    public static let markdownFile = MeetingFiles.notesMarkdown
    public static let jsonFile = MeetingFiles.notes

    public static let screenshotLinkPattern: String = {
        let folders = [MeetingFiles.screenshots, MeetingFiles.legacyNames[MeetingFiles.screenshots]].compactMap { $0 }
        return #"!\[[^\]]*\]\(((?:"# + folders.joined(separator: "|") + #")/[^)\s]+)\)"#
    }()

    public static func hasContent(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func nextScreenshot(existing: [String], folder: String, extension fileExtension: String = "png")
        -> String
    {
        let used = existing.compactMap { name -> Int? in
            let base = (name as NSString).deletingPathExtension
            return base.count == 3 ? Int(base) : nil
        }
        return String(format: "\(folder)/%03d.\(fileExtension)", (used.max() ?? 0) + 1)
    }

    public static func timestamp(_ seconds: Double) -> String { WindowRules.duration(seconds) }

    public enum Cleanup: Equatable {
        case deleteFolder
        case removeMedia([String])
        case leaveAlone
    }

    public static func cleanup(files: Set<String>, hasNotes: Bool) -> Cleanup {
        let own = MeetingFiles.ownRecordingFiles.union(MeetingFiles.ownNoteFiles)
        guard withoutOwnTemporaries(files).isSubset(of: own) else { return .leaveAlone }
        if !hasNotes {
            return .deleteFolder
        }
        return .removeMedia(MeetingFiles.ownMediaFiles.filter { files.contains($0) })
    }

    public static func holdsOnlyANote(files: Set<String>) -> Bool {
        withoutOwnTemporaries(files).isSubset(of: MeetingFiles.ownNoteFiles.union([MeetingFiles.meta]))
    }

    private static func withoutOwnTemporaries(_ files: Set<String>) -> Set<String> {
        files.filter { !MeetingFiles.isOwnTemporary($0) }
    }
}
