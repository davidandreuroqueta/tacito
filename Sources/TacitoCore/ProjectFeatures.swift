import Foundation

struct ProjectFeatures {
    static let appWords: Set<String> = ["teams", "zoom", "meet", "slack", "webex", "facetime", "browser", "manual"]
    static let commonShare = 0.5
    static let commonMinimum = 4

    let people: [Set<String>]
    let words: [Set<String>]
    let personWeight: [String: Double]
    let wordWeight: [String: Double]
    private let excluded: Set<String>

    init(history: [ProjectSample], me: [String]) {
        let mine = Set(me.compactMap { Self.person($0) })
        let rawPeople = history.map { Set($0.participants.compactMap { Self.person($0) }).subtracting(mine) }
        let counts = Self.frequencies(rawPeople)
        let limit = Double(history.count) * Self.commonShare
        let common =
            history.count >= Self.commonMinimum ? Set(counts.filter { Double($0.value) > limit }.keys) : []
        excluded = mine.union(common)
        people = rawPeople.map { $0.subtracting(common) }
        words = history.map { Self.words($0.title) }
        personWeight = Self.inverse(Self.frequencies(people), total: history.count)
        wordWeight = Self.inverse(Self.frequencies(words), total: history.count)
    }

    func describe(title: String, participants: [String]) -> (people: Set<String>, words: Set<String>) {
        (Set(participants.compactMap { Self.person($0) }).subtracting(excluded), Self.words(title))
    }

    func jaccard(_ left: Set<String>, _ right: Set<String>, weights: [String: Double]) -> Double {
        guard !left.isEmpty, !right.isEmpty else { return 0 }
        let shared = left.intersection(right).reduce(0) { $0 + (weights[$1] ?? 1) }
        guard shared > 0 else { return 0 }
        let all = left.union(right).reduce(0) { $0 + (weights[$1] ?? Self.unseenWeight(weights)) }
        return all > 0 ? shared / all : 0
    }

    static func person(_ raw: String) -> String? {
        let folded = raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let clean = folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return clean.isEmpty ? nil : clean
    }

    static func words(_ title: String) -> Set<String> {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let parts = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(parts.filter { $0.count > 2 && !$0.allSatisfy(\.isNumber) && !appWords.contains($0) })
    }

    private static func frequencies(_ sets: [Set<String>]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for set in sets { for item in set { counts[item, default: 0] += 1 } }
        return counts
    }

    private static func inverse(_ counts: [String: Int], total: Int) -> [String: Double] {
        counts.mapValues { log(Double(total + 1) / Double($0)) + 1 }
    }

    private static func unseenWeight(_ weights: [String: Double]) -> Double {
        weights.values.max() ?? 1
    }
}
