import Foundation
import TacitoCore

enum Preferences {
    private static var defaults: UserDefaults { .standard }
    static var withScreen: Bool {
        get { defaults.bool(forKey: "recordScreen") }
        set { defaults.set(newValue, forKey: "recordScreen") }
    }
    static var openNotes: Bool {
        get { defaults.object(forKey: "openNotes") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "openNotes") }
    }
    static var backgroundTranscription: Bool? {
        get { defaults.object(forKey: "backgroundTranscription") as? Bool }
        set { defaults.set(newValue, forKey: "backgroundTranscription") }
    }
    static var showLiveTranscript: Bool {
        get { defaults.bool(forKey: "showLiveTranscript") }
        set { defaults.set(newValue, forKey: "showLiveTranscript") }
    }
    static var agendaWritten: String? {
        get { defaults.string(forKey: "agendaWritten") }
        set { defaults.set(newValue, forKey: "agendaWritten") }
    }
    static var mainFullScreen: Bool {
        get { defaults.bool(forKey: "mainFullScreen") }
        set { defaults.set(newValue, forKey: "mainFullScreen") }
    }
    static var playbackSpeed: PlaybackSpeed {
        get { PlaybackSpeed(rawValue: defaults.double(forKey: "playbackSpeed")) ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: "playbackSpeed") }
    }
    static var assistantOpen: Bool {
        get { defaults.object(forKey: "assistantOpen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "assistantOpen") }
    }
}
