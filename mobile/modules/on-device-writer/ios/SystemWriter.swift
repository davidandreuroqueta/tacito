import ExpoModulesCore
import Foundation
import FoundationModels

@available(iOS 26, *)
@Generable
struct Assignment {
  @Guide(description: "The work to do, as one short sentence")
  let what: String
  @Guide(description: "The name of the person who will do it, or an empty text when nobody is named")
  let who: String
}

@available(iOS 26, *)
@Generable
struct Extract {
  @Guide(description: "The facts and topics that matter, each as one short sentence", .maximumCount(6))
  let points: [String]
  @Guide(description: "What the people agreed on. Empty when nothing was decided", .maximumCount(5))
  let decisions: [String]
  @Guide(description: "The work somebody said they will do. Empty when there is none", .maximumCount(6))
  let tasks: [Assignment]
}

@available(iOS 26, *)
@Generable
struct Digest {
  @Guide(description: "A concrete title of 3 to 8 words, without a date")
  let title: String
  @Guide(description: "What the conversation was about and how it ended, in 2 to 4 sentences")
  let overview: String
  @Guide(description: "The points that matter most, without repeating any", .maximumCount(6))
  let points: [String]
}

@available(iOS 26, *)
struct SystemWriter {
  let language: String

  static func availability(in language: String) -> String {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available: return model.supportsLocale(Locale(identifier: language)) ? "ready" : "unsupported"
    case .unavailable(.appleIntelligenceNotEnabled): return "off"
    case .unavailable(.modelNotReady): return "downloading"
    case .unavailable: return "unsupported"
    }
  }

  func read(_ text: String) async throws -> [String: Any] {
    let extract = try await answer(
      to: "Part of the transcript:\n\n\(text)",
      with: """
        You take notes of a conversation recorded in a room. The transcript is automatic: it does not say who \
        speaks and some words are wrong. Write only what is said in it. Never invent names, figures or dates.
        """,
      as: Extract.self)
    return [
      "points": extract.points,
      "decisions": extract.decisions,
      "tasks": extract.tasks.map { ["what": $0.what, "who": $0.who] },
    ]
  }

  func write(_ notes: String) async throws -> [String: Any] {
    let digest = try await answer(
      to: "Notes, in the order they were taken:\n\n\(notes)",
      with: """
        You write the summary of a conversation from the notes somebody took of it. Use plain words and only what \
        the notes say. Never invent names, figures or dates.
        """,
      as: Digest.self)
    return ["title": digest.title, "overview": digest.overview, "points": digest.points]
  }

  private func answer<Content: Generable>(
    to prompt: String, with instructions: String, as type: Content.Type
  ) async throws -> Content {
    let name = Locale(identifier: "en").localizedString(forLanguageCode: language) ?? "English"
    let session = LanguageModelSession(
      model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
      instructions: """
        The person's locale is \(language == "es" ? "es_ES" : "en_GB").
        \(instructions)
        You MUST respond in \(name).
        """)
    do {
      return try await session.respond(
        to: prompt, generating: type, options: GenerationOptions(samplingMode: .greedy)
      ).content
    } catch where Self.isRefusal(error) {
      throw Exception(
        name: "SummaryRefused", description: String(describing: error), code: "ERR_SUMMARY_REFUSED")
    }
  }

  private static func isRefusal(_ error: Error) -> Bool {
    if #available(iOS 27, *), let error = error as? LanguageModelError {
      switch error {
      case .guardrailViolation, .refusal: return true
      default: return false
      }
    }
    switch error as? LanguageModelSession.GenerationError {
    case .guardrailViolation, .refusal: return true
    default: return false
    }
  }
}
