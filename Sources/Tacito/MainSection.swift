import TacitoCore

enum MainSection: String, CaseIterable {
    case home, meetings, people, dictionary, settings, connect

    var title: String {
        switch self {
        case .home: return L10n.text("Home")
        case .meetings: return L10n.text("Meetings")
        case .people: return L10n.text("People")
        case .dictionary: return L10n.text("Dictionary")
        case .settings: return L10n.text("Settings")
        case .connect: return L10n.text("Connect your AI")
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .meetings: return "text.bubble"
        case .people: return "person.2"
        case .dictionary: return "character.book.closed"
        case .settings: return "gearshape"
        case .connect: return "point.3.connected.trianglepath.dotted"
        }
    }

    static let navigation: [MainSection] = [.home, .meetings, .people, .dictionary]
}
