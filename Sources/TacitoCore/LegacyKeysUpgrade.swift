import Foundation

extension LegacyKeys {
    public static func upgrade(_ kind: Kind, _ data: Data) -> Data {
        guard let object = try? JSONSerialization.jsonObject(with: data),
            let upgraded = try? JSONSerialization.data(withJSONObject: upgrade(kind, object: object))
        else { return data }
        return upgraded
    }

    public static func upgrade(_ kind: Kind, object: Any) -> Any {
        guard let table = table[kind] else { return object }
        var upgraded = object
        for (path, mapping) in table.values {
            upgraded = edit(upgraded, steps(path)[...], walked: "", table) { parent, key in
                for name in [key, table.rename[path]].compactMap({ $0 }) {
                    if let value = parent[name] as? String, let current = mapping[value] { parent[name] = current }
                }
            }
        }
        for path in table.rename.keys.sorted(by: { steps($0).count > steps($1).count }) {
            guard let current = table.rename[path] else { continue }
            upgraded = edit(upgraded, steps(path)[...], walked: "", table) { parent, key in
                guard let value = parent.removeValue(forKey: key) else { return }
                if parent[current] == nil { parent[current] = value }
            }
        }
        guard var document = upgraded as? [String: Any] else { return upgraded }
        if kind == .meta, !(document["version"] is Bool), document["version"] as? Int == legacyMetaVersion {
            document["version"] = metaVersion
        }
        if kind == .summary, let tasks = document["tasks"] as? [Any] { document["tasks"] = tasks.map(withLinks) }
        return document
    }

    public static let metaVersion = 3
    private static let legacyMetaVersion = 2
    private static let items = "[]"
    private static let mapValues = "{}"

    static func steps(_ path: String) -> [String] {
        path.split(separator: ".").flatMap { part -> [String] in
            var name = String(part)
            var lists: [String] = []
            while name.hasSuffix(items) {
                name.removeLast(items.count)
                lists.append(items)
            }
            return (name.isEmpty ? [] : [name]) + lists
        }
    }

    private static func edit(
        _ node: Any, _ steps: ArraySlice<String>, walked: String, _ table: Table,
        _ change: (inout [String: Any], String) -> Void
    ) -> Any {
        guard let step = steps.first else { return node }
        let rest = steps.dropFirst()
        if step == items {
            guard let list = node as? [Any] else { return node }
            return list.map { edit($0, rest, walked: walked + items, table, change) }
        }
        guard var object = node as? [String: Any] else { return node }
        let path = walked.isEmpty ? step : "\(walked).\(step)"
        if rest.isEmpty {
            change(&object, step)
        } else if step == mapValues {
            for (key, value) in object { object[key] = edit(value, rest, walked: path, table, change) }
        } else {
            for key in [step, table.rename[path]].compactMap({ $0 }) {
                if let value = object[key] { object[key] = edit(value, rest, walked: path, table, change) }
            }
        }
        return object
    }

    private static func withLinks(_ item: Any) -> Any {
        guard var task = item as? [String: Any], task["linear"] != nil || task["linear_url"] != nil else { return item }
        let ref = task.removeValue(forKey: "linear") as? String ?? ""
        let url = task.removeValue(forKey: "linear_url") as? String ?? ""
        var links = task["links"] as? [String: Any] ?? [:]
        if links["linear"] == nil, !ref.isEmpty || !url.isEmpty {
            var link: [String: Any] = [:]
            if !ref.isEmpty { link["ref"] = ref }
            if !url.isEmpty { link["url"] = url }
            links["linear"] = link
        }
        task["links"] = links
        return task
    }
}
