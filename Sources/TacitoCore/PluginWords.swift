import Foundation

public enum PluginWords {
    public static func scope(_ scope: String) -> (symbol: String, text: String) {
        switch scope {
        case "meeting.meta": return ("info.circle", L10n.text("Title, date and participants of the meeting"))
        case "summary": return ("text.alignleft", L10n.text("The meeting summary"))
        case "tasks": return ("checklist", L10n.text("The tasks of the meeting"))
        case "notes": return ("square.and.pencil", L10n.text("Your notes"))
        case "transcript": return ("text.quote", L10n.text("The full transcript"))
        case "segments": return ("waveform", L10n.text("What is being said, while you record"))
        default: return ("questionmark.circle", scope)
        }
    }

    public static func event(_ event: String) -> (symbol: String, text: String) {
        switch event {
        case "meeting.processed": return ("checkmark.seal", L10n.text("When a meeting has been processed"))
        case "meeting.send": return ("square.and.arrow.up", L10n.text("When you send a meeting"))
        case "task.send": return ("paperplane", L10n.text("When you send tasks from the Overview tab"))
        case "live.segments": return ("dot.radiowaves.left.and.right", L10n.text("Every few seconds while you record"))
        case "brief.daily": return ("sunrise", L10n.text("With the daily brief"))
        default: return ("bolt", event)
        }
    }
}
