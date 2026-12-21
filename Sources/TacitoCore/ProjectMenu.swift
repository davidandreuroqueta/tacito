import Foundation

public enum ProjectChoice: Equatable, Sendable {
    case project(String)
    case none
    case new

    public var decision: ProjectDecision? {
        switch self {
        case .project(let name): return ProjectDecision(project: name, source: .you)
        case .none: return ProjectDecision(project: nil, source: .you)
        case .new: return nil
        }
    }
}

public struct ProjectState: Equatable, Sendable {
    public var decision: ProjectDecision?
    public var names: [String]
    public var reason: ProjectGuess.Reason?

    public init(decision: ProjectDecision?, names: [String], reason: ProjectGuess.Reason? = nil) {
        self.decision = decision
        self.names = names
        self.reason = reason
    }

    public init(guess: ProjectGuess) {
        self.init(decision: guess.decision, names: guess.ranked, reason: guess.reason)
    }

    public var title: String {
        guard let decision else { return L10n.text("Choose a project") }
        return decision.project ?? L10n.text("No project")
    }

    public var status: String? {
        let level: String
        switch decision?.source {
        case .auto?: level = L10n.text("assigned automatically")
        case .suggested?: level = L10n.text("suggested")
        default: return nil
        }
        guard let reason else { return level }
        switch reason {
        case .series: return level + L10n.text(", same calendar series")
        case .attendees: return level + L10n.text(", by the attendees")
        case .title: return level + L10n.text(", by the title")
        }
    }

    public var choices: [ProjectChoice] {
        var names = self.names
        if let current = decision?.project, !Self.contains(names, current) { names.insert(current, at: 0) }
        return names.map(ProjectChoice.project) + [.none, .new]
    }

    public func isSelected(_ choice: ProjectChoice) -> Bool {
        guard let decision else { return false }
        switch choice {
        case .project(let name): return decision.project.map { Self.same($0, name) } ?? false
        case .none: return decision.project == nil
        case .new: return false
        }
    }

    public static func label(_ choice: ProjectChoice) -> String {
        switch choice {
        case .project(let name): return name
        case .none: return L10n.text("No project")
        case .new: return L10n.text("New project…")
        }
    }

    public func choosing(_ choice: ProjectChoice) -> ProjectState {
        guard var decision = choice.decision else { return self }
        var names = self.names
        if let name = decision.project {
            if let existing = names.first(where: { Self.same($0, name) }) {
                decision.project = existing
            } else {
                names.insert(name, at: 0)
            }
        }
        return ProjectState(decision: decision, names: names)
    }

    static func same(_ left: String, _ right: String) -> Bool { left.caseInsensitiveCompare(right) == .orderedSame }

    static func contains(_ names: [String], _ name: String) -> Bool { names.contains { same($0, name) } }
}
