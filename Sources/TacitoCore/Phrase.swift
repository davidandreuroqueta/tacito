import Foundation

public struct Phrase: Equatable, Sendable {
    public let text: String
    public let english: String

    public init(text: String, english: String) {
        self.text = text
        self.english = english
    }

    public init(verbatim: String) { self.init(text: verbatim, english: verbatim) }

    public static let unknown = Phrase(verbatim: "?")

    public var argument: PhraseArgument { PhraseArgument(self) }
}

public protocol EnglishDescribable {
    var english: String { get }
}

public final class PhraseArgument: NSObject, Sendable {
    public static let englishKey = "TacitoEnglishDescription"
    public let phrase: Phrase

    public init(_ phrase: Phrase) { self.phrase = phrase }

    public convenience init(_ error: Error) {
        self.init(Phrase(text: error.localizedDescription, english: PhraseArgument.english(of: error)))
    }

    public override var description: String { phrase.text }

    public static func english(of error: Error) -> String {
        if let described = error as? EnglishDescribable { return described.english }
        let failure = error as NSError
        if let english = failure.userInfo[englishKey] as? String { return english }
        var text = "\(failure.domain) \(failure.code)"
        if let path = failure.userInfo[NSFilePathErrorKey] as? String { text += " " + path }
        if let underlying = failure.userInfo[NSUnderlyingErrorKey] as? Error {
            text += " (" + english(of: underlying) + ")"
        }
        return text
    }
}

extension CVarArg {
    var inEnglish: CVarArg { (self as? PhraseArgument)?.phrase.english ?? self }
}

extension Phrase {
    public static func + (left: Phrase, right: Phrase) -> Phrase {
        Phrase(text: left.text + right.text, english: left.english + right.english)
    }
}
