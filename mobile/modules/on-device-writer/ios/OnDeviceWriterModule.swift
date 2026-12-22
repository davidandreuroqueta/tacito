import ExpoModulesCore

public final class OnDeviceWriterModule: Module {
  public func definition() -> ModuleDefinition {
    Name("OnDeviceWriter")

    Function("availability") { (language: String) -> String in
      guard #available(iOS 26, *) else { return "unsupported" }
      return SystemWriter.availability(in: language)
    }

    AsyncFunction("read") { (text: String, language: String) async throws -> [String: Any] in
      guard #available(iOS 26, *) else { throw OnDeviceWriterError.unsupported }
      return try await SystemWriter(language: language).read(text)
    }

    AsyncFunction("write") { (notes: String, language: String) async throws -> [String: Any] in
      guard #available(iOS 26, *) else { throw OnDeviceWriterError.unsupported }
      return try await SystemWriter(language: language).write(notes)
    }
  }
}

enum OnDeviceWriterError: LocalizedError {
  case unsupported

  var errorDescription: String? { "this phone cannot write summaries" }
}
