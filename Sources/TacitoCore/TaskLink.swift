import Foundation

public struct TaskLink: Codable, Hashable, Sendable {
    public var ref: String
    public var url: String?

    public init(ref: String, url: String? = nil) {
        self.ref = ref
        self.url = url
    }

    public var link: URL? {
        guard let text = url, let link = URL(string: text), link.scheme?.lowercased() == "https" else { return nil }
        return link
    }
}
