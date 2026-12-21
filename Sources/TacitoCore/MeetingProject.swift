import Foundation

public enum ProjectSource: String, Sendable, CaseIterable {
    case you, suggested, auto, imported

    public var weight: Double { self == .you || self == .imported ? 1 : 0.5 }
}

public struct ProjectSample: Equatable, Sendable {
    public var title: String
    public var participants: [String]
    public var series: String?
    public var project: String?
    public var source: ProjectSource
    public var start: String

    public init(
        title: String, participants: [String], series: String?, project: String?, source: ProjectSource,
        start: String = ""
    ) {
        self.title = title
        self.participants = participants
        self.series = series
        self.project = project
        self.source = source
        self.start = start
    }
}

public struct ProjectDecision: Equatable, Sendable {
    public var project: String?
    public var source: ProjectSource

    public init(project: String?, source: ProjectSource) {
        self.project = project
        self.source = source
    }
}

public enum MeetingProject {
    public static let projectKey = "project"
    public static let sourceKey = "project_source"

    public static func decision(_ meta: [String: Any]) -> ProjectDecision? {
        let project = name(meta[projectKey] as? String)
        if let raw = meta[sourceKey] as? String, let source = ProjectSource(rawValue: raw) {
            return ProjectDecision(project: project, source: source)
        }
        return project.map { ProjectDecision(project: $0, source: .imported) }
    }

    public static func assigned(_ meta: [String: Any], _ decision: ProjectDecision) -> [String: Any] {
        var changed = meta
        changed[projectKey] = name(decision.project) ?? NSNull()
        changed[sourceKey] = decision.source.rawValue
        return changed
    }

    public static func sample(_ meta: [String: Any]) -> ProjectSample? {
        guard let decision = decision(meta) else { return nil }
        let event = meta["event"] as? [String: Any]
        return ProjectSample(
            title: meta["title"] as? String ?? "", participants: meta["participants"] as? [String] ?? [],
            series: event?["id"] as? String, project: decision.project, source: decision.source,
            start: meta["start"] as? String ?? "")
    }

    public static func name(_ raw: String?) -> String? {
        let cleaned = (raw ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return cleaned.isEmpty ? nil : cleaned
    }
}

public enum ProjectList {
    public static let fileName = "projects.json"
    public static let version = 1

    public static func read(_ data: Data?) -> [String] {
        guard let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let names = object["projects"] as? [String]
        else { return [] }
        return merged(names, [])
    }

    public static func adding(_ name: String, to data: Data?) -> (name: String, data: Data)? {
        guard let clean = MeetingProject.name(name) else { return nil }
        let current = read(data)
        let existing = current.first { $0.caseInsensitiveCompare(clean) == .orderedSame }
        let names = existing == nil ? current + [clean] : current
        let object: [String: Any] = ["version": version, "projects": names]
        guard let encoded = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]) else {
            return nil
        }
        return (existing ?? clean, encoded)
    }

    public static func merged(_ first: [String], _ second: [String]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for raw in first + second {
            guard let name = MeetingProject.name(raw), seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
        }
        return names
    }
}
