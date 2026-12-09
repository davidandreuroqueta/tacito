import Foundation

public enum Mailto {
    static let allowed: CharacterSet = {
        var characters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        characters.insert(charactersIn: "-._~")
        return characters
    }()

    public static func isValid(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), email.count <= 254 else { return false }
        return email.rangeOfCharacter(from: CharacterSet(charactersIn: " ,;?&<>\"'\n\r\t:/")) == nil
    }

    static func encode(_ text: String, extra: String = "") -> String {
        var characters = allowed
        characters.insert(charactersIn: extra)
        return text.addingPercentEncoding(withAllowedCharacters: characters) ?? ""
    }

    public static func url(to: [String], subject: String, body: String) -> URL? {
        let destination = to.filter(isValid).map { encode($0, extra: "@") }.joined(separator: ",")
        let crlfBody = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        var queryItems: [String] = []
        if !subject.isEmpty { queryItems.append("subject=" + encode(subject)) }
        if !crlfBody.isEmpty { queryItems.append("body=" + encode(crlfBody)) }
        return URL(
            string: "mailto:" + destination + (queryItems.isEmpty ? "" : "?" + queryItems.joined(separator: "&")))
    }
}
