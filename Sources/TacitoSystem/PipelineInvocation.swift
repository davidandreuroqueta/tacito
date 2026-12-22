import Foundation
import TacitoCore

public struct PipelineInvocation: Sendable {
    public let python: String

    public init(python: String) { self.python = python }

    public static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] =
            "/opt/homebrew/bin:/usr/local/bin:" + NSString(string: "~/.local/bin").expandingTildeInPath + ":"
            + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["PYTHONUNBUFFERED"] = "1"
        environment["TACITO_UI_LANGUAGE"] = L10n.code
        return environment
    }

    public func request(
        _ arguments: [String], timeout: Double, input: Data? = nil, outputFile: URL? = nil
    ) -> ProcessRequest {
        ProcessRequest(
            executable: python, arguments: PipelineCommand.invocation(arguments),
            environment: PipelineInvocation.environment, timeout: timeout, input: input, outputFile: outputFile)
    }

    public func run(
        _ name: String, _ request: ProcessRequest, onStart: (RunningProcess) -> Bool = { _ in true }
    ) -> Result<ProcessOutput, CommandFailure> {
        let result = ProcessRunner.run(request, onStart: onStart).mapError(PipelineInvocation.describe)
        if case .failure(let failure) = result { Log.write("\(name): failed: \(failure.english)") }
        return result
    }

    public func command<T>(
        _ name: String, _ request: ProcessRequest, onStart: (RunningProcess) -> Bool = { _ in true },
        interpret: (ProcessOutput) -> Result<T, CommandFailure>
    ) -> Result<T, CommandFailure> {
        let launched = ProcessRunner.run(request, onStart: onStart).mapError(PipelineInvocation.describe)
        let result = launched.flatMap(interpret)
        switch (launched, result) {
        case (.success(let output), .success):
            Log.write("\(name): ok in \(String(format: "%.1f", output.duration)) s")
        case (.success(let output), .failure(let failure)):
            Log.write(
                "\(name): failed: \(failure.english)" + (output.errors.isEmpty ? "" : " · " + output.errors))
        case (.failure(let failure), _):
            Log.write("\(name): failed: \(failure.english)")
        }
        return result
    }

    static func describe(_ failure: ProcessFailure) -> CommandFailure {
        switch failure {
        case .cannotStart(let reason):
            return CommandFailure(L10n.phrase("the pipeline does not start: %@", reason.argument))
        case .timedOut(let seconds): return CommandFailure(L10n.phrase("did not answer in %lld s", Int(seconds)))
        case .cancelled: return CommandFailure(L10n.phrase("cancelled"))
        }
    }
}
