import TacitoCore

enum MainSection: String, CaseIterable {
    case meetings, people, settings
    var title: String {
        switch self {
        case .meetings: return L10n.text("Meetings")
        case .people: return L10n.text("People")
        case .settings: return L10n.text("Settings")
        }
    }
}
