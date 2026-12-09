import Foundation

public enum People {
    public static let budget: Double = 30
    public static let maxLibrary = 50_000_000

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    public static func keys(_ name: String) -> Set<String> {
        let base =
            name.trimmingCharacters(in: .whitespaces).split(separator: "@", maxSplits: 1).first.map(String.init) ?? ""
        let clean = base.replacingOccurrences(of: "[._+\\-]", with: " ", options: .regularExpression)
        return Set(words(withoutParentheses(clean)).filter { $0.count >= 2 && Int($0) == nil })
    }

    public static func withoutParentheses(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s*\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    public static func isSame(_ first: String, _ second: String) -> Bool {
        if first.trimmingCharacters(in: .whitespaces).lowercased()
            == second.trimmingCharacters(in: .whitespaces).lowercased()
        {
            return true
        }
        let firstKeys = keys(first)
        let secondKeys = keys(second)
        guard !firstKeys.isEmpty, !secondKeys.isEmpty else { return false }
        return firstKeys.isSubset(of: secondKeys) || secondKeys.isSubset(of: firstKeys)
    }

    public static func isMe(_ name: String, me: String) -> Bool {
        let nameWords = words(name)
        let meWords = words(me)
        return !meWords.isEmpty && Array(nameWords.prefix(meWords.count)) == meWords
    }

    static func isEmail(_ text: String) -> Bool { text.contains("@") }

    private struct Group {
        var name: String
        var email: String?
        var meetings = 0
        var last: String?
        var knownVoice = false
        var invitedToday = false
        var variants: [String]
    }

    private static func groupIndex(_ groups: [Group], matching name: String) -> Int? {
        groups.firstIndex { group in group.variants.contains { isSame($0, name) } }
    }

    private static func bestName(_ current: String, _ new: String) -> String {
        let clean = withoutParentheses(new)
        if isEmail(current) && !isEmail(clean) { return clean }
        return current
    }

    private static func add(_ raw: String, to groups: inout [Group], me: String) -> Int? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !keys(name).isEmpty, !isMe(name, me: me) else { return nil }
        guard let position = groupIndex(groups, matching: name) else {
            groups.append(
                Group(
                    name: isEmail(name) ? name : withoutParentheses(name), email: isEmail(name) ? name : nil,
                    variants: [name]))
            return groups.count - 1
        }
        groups[position].name = bestName(groups[position].name, name)
        if isEmail(name), groups[position].email == nil { groups[position].email = name }
        if !groups[position].variants.contains(name) { groups[position].variants.append(name) }
        return position
    }

    public static func select(
        index participations: [IndexParticipation], invited: [String],
        known: [String], me: String
    ) -> [PersonEntry] {
        var groups: [Group] = []
        for participation in participations {
            let positions = participation.participants.compactMap { add($0, to: &groups, me: me) }
            for position in Set(positions) {
                groups[position].meetings += 1
                if (groups[position].last ?? "") < participation.date { groups[position].last = participation.date }
            }
        }
        for name in invited {
            if let position = add(name, to: &groups, me: me) { groups[position].invitedToday = true }
        }
        for name in known {
            if let position = add(name, to: &groups, me: me) { groups[position].knownVoice = true }
        }
        return
            groups
            .map {
                PersonEntry(
                    name: $0.name, email: $0.email, meetings: $0.meetings, last: $0.last,
                    knownVoice: $0.knownVoice, invitedToday: $0.invitedToday)
            }
            .sorted { first, second in
                if first.invitedToday != second.invitedToday { return first.invitedToday }
                if first.meetings != second.meetings { return first.meetings > second.meetings }
                return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
            }
    }

    public static func filter(_ list: [PersonEntry], _ text: String) -> [PersonEntry] {
        let queryWords = words(text)
        guard !queryWords.isEmpty else { return list }
        return list.filter { person in
            let searchable = words(person.name + " " + (person.email ?? "")).joined(separator: " ")
            return queryWords.allSatisfy { searchable.contains($0) }
        }
    }

    public static func initials(_ name: String) -> String {
        let base = withoutParentheses(name).split(separator: "@").first.map(String.init) ?? name
        let firstWords = base.split(whereSeparator: { !$0.isLetter }).prefix(2)
        return firstWords.compactMap { $0.first.map { String($0).uppercased() } }.joined()
    }

    public static func knownVoices(_ library: Data) -> [String: Int] {
        guard library.count <= maxLibrary,
            let document = (try? JSONSerialization.jsonObject(with: library))
                .map({ LegacyKeys.upgrade(.voiceLibrary, object: $0) }) as? [String: Any],
            let people = document["people"] as? [String: Any]
        else { return [:] }
        var counts: [String: Int] = [:]
        for (name, samples) in people { counts[name] = (samples as? [Any])?.count ?? 0 }
        return counts.filter { $0.value > 0 }
    }

    public static func mcpRequest(name: String) -> String {
        let initialize: [String: Any] = [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": [
                "protocolVersion": "2025-06-18", "capabilities": [String: Any](),
                "clientInfo": ["name": "tacito-app", "version": "1"],
            ],
        ]
        let call: [String: Any] = [
            "jsonrpc": "2.0", "id": 2, "method": "tools/call",
            "params": ["name": "person", "arguments": ["name": String(name.prefix(300))]],
        ]
        return [initialize, call].compactMap { message in
            (try? JSONSerialization.data(withJSONObject: message)).map { String(decoding: $0, as: UTF8.self) }
        }.joined(separator: "\n") + "\n"
    }

    public static func parseMCP(_ output: String) -> Result<PersonProfile, CommandFailure> {
        for line in output.split(whereSeparator: \.isNewline) {
            guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                message["id"] as? Int == 2
            else { continue }
            if let error = message["error"] as? [String: Any] {
                return .failure(
                    (error["message"] as? String).map(CommandFailure.init) ?? CommandFailure(L10n.phrase("MCP error")))
            }
            guard let result = message["result"] as? [String: Any], let content = result["content"] as? [[String: Any]],
                let text = content.first?["text"] as? String
            else { return .failure(CommandFailure(L10n.phrase("MCP answer without text"))) }
            if result["isError"] as? Bool == true {
                let error = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
                return .failure(CommandFailure(error?["error"] as? String ?? text))
            }
            guard let profile = PipelineCommand.read(PersonProfile.self, Data(text.utf8)) else {
                return .failure(CommandFailure(L10n.phrase("profile in another format")))
            }
            return .success(profile)
        }
        return .failure(CommandFailure(L10n.phrase("the MCP did not answer")))
    }

    public static func task(_ text: String, in summary: MeetingSummary?) -> MeetingTask? {
        summary?.tasks.first {
            $0.text.trimmingCharacters(in: .whitespaces) == text.trimmingCharacters(in: .whitespaces)
        }
    }

    public static func voice(_ name: String, in voices: [Voice]) -> Voice? {
        voices.first { voice in voice.name.map { isSame(name, $0) } ?? false }
    }
}
