import Foundation

public struct ProjectGuess: Equatable, Sendable {
    public enum Level: String, Sendable {
        case ask, suggest, auto
    }

    public enum Reason: Equatable, Sendable {
        case series(Int)
        case attendees
        case title
    }

    public var level: Level
    public var project: String?
    public var ranked: [String]
    public var reason: Reason?

    public static let historyLimit = 300
    public static let autoConfidence = 0.85
    public static let autoEvidence = 3
    public static let suggestConfidence = 0.5
    public static let suggestSimilarity = 0.25
    public static let evidenceSimilarity = 0.5

    public var decision: ProjectDecision? {
        switch level {
        case .ask: return nil
        case .suggest: return ProjectDecision(project: project, source: .suggested)
        case .auto: return ProjectDecision(project: project, source: .auto)
        }
    }

    public static func make(
        title: String, participants: [String], series: String?, history: [ProjectSample], known: [String] = [],
        me: [String] = []
    ) -> ProjectGuess {
        let recent = Array(history.sorted { $0.start > $1.start }.prefix(historyLimit))
        let features = ProjectFeatures(history: recent, me: me)
        let meeting = features.describe(title: title, participants: participants)
        let names = ProjectList.merged(recent.compactMap(\.project), known)
        let canonical = Dictionary(names.map { ($0.lowercased(), $0) }) { first, _ in first }
        var votes: [String?: Double] = [:]
        var evidence: [String?: Int] = [:]
        var seriesCount: [String?: Int] = [:]
        var signal: [String?: (people: Double, words: Double)] = [:]
        var best = 0.0
        for (index, sample) in recent.enumerated() {
            let sameSeries = series != nil && sample.series == series
            let people = features.jaccard(meeting.people, features.people[index], weights: features.personWeight)
            let words = features.jaccard(meeting.words, features.words[index], weights: features.wordWeight)
            let similarity = sameSeries ? 1 : 0.65 * people + 0.35 * words
            guard similarity > 0 else { continue }
            let key = sample.project.map { canonical[$0.lowercased()] ?? $0 }
            best = max(best, similarity)
            votes[key, default: 0] += similarity * similarity * sample.source.weight
            if similarity >= evidenceSimilarity && sample.source.weight >= 1 { evidence[key, default: 0] += 1 }
            if sameSeries { seriesCount[key, default: 0] += 1 }
            let previous = signal[key] ?? (0, 0)
            signal[key] = (max(previous.people, people), max(previous.words, words))
        }
        let total = votes.values.reduce(0, +)
        let ordered = ranking(votes: votes, history: recent, names: names)
        let leaders = votes.sorted { $0.value > $1.value }
        guard let winner = leaders.first, total > 0, leaders.dropFirst().first?.value != winner.value
        else { return ProjectGuess(level: .ask, project: nil, ranked: ordered, reason: nil) }
        let confidence = winner.value / total
        let level: Level =
            confidence >= autoConfidence && (evidence[winner.key] ?? 0) >= autoEvidence
            ? .auto : confidence >= suggestConfidence && best >= suggestSimilarity ? .suggest : .ask
        guard level != .ask else { return ProjectGuess(level: .ask, project: nil, ranked: ordered, reason: nil) }
        let reason: Reason
        if let count = seriesCount[winner.key], count > 0 {
            reason = .series(count)
        } else {
            let strongest = signal[winner.key] ?? (0, 0)
            reason = strongest.people >= strongest.words ? .attendees : .title
        }
        return ProjectGuess(level: level, project: winner.key, ranked: ordered, reason: reason)
    }

    public static func names(history: [ProjectSample], known: [String]) -> [String] {
        let recent = history.sorted { $0.start > $1.start }
        return ranking(votes: [:], history: recent, names: ProjectList.merged(recent.compactMap(\.project), known))
    }

    static func ranking(votes: [String?: Double], history: [ProjectSample], names: [String]) -> [String] {
        var uses: [String: Int] = [:]
        var lastUse: [String: Int] = [:]
        for (index, sample) in history.enumerated() {
            guard let project = sample.project else { continue }
            uses[project.lowercased(), default: 0] += 1
            lastUse[project.lowercased()] = min(lastUse[project.lowercased()] ?? index, index)
        }
        let order = Dictionary(names.enumerated().map { ($0.element.lowercased(), $0.offset) }) { first, _ in first }
        return names.sorted { left, right in
            let a = left.lowercased()
            let b = right.lowercased()
            let voteA = votes[left] ?? 0
            let voteB = votes[right] ?? 0
            if voteA != voteB { return voteA > voteB }
            if uses[a, default: 0] != uses[b, default: 0] { return uses[a, default: 0] > uses[b, default: 0] }
            if lastUse[a, default: .max] != lastUse[b, default: .max] {
                return lastUse[a, default: .max] < lastUse[b, default: .max]
            }
            return order[a, default: 0] < order[b, default: 0]
        }
    }
}
