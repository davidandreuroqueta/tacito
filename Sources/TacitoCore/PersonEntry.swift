import Foundation

public struct PersonEntry: Equatable, Hashable, Identifiable, Sendable {
    public var name: String
    public var email: String?
    public var meetings: Int
    public var last: String?
    public var knownVoice: Bool
    public var invitedToday: Bool
    public var id: String { name }
}

public struct IndexParticipation: Equatable, Sendable {
    public var date: String
    public var participants: [String]

    public init(date: String, participants: [String]) {
        self.date = date
        self.participants = participants
    }
}
