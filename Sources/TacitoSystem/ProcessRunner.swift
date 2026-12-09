import Foundation
import TacitoCore

public struct ProcessRequest: Sendable {
    public var executable: String
    public var arguments: [String]
    public var environment: [String: String]?
    public var timeout: Double
    public var input: Data?
    public var outputFile: URL?
    public var killGrace: Double

    public init(
        executable: String, arguments: [String], environment: [String: String]? = nil, timeout: Double,
        input: Data? = nil, outputFile: URL? = nil, killGrace: Double = 3
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.timeout = timeout
        self.input = input
        self.outputFile = outputFile
        self.killGrace = killGrace
    }
}

public struct ProcessOutput: Equatable, Sendable {
    public var output: String
    public var errors: String
    public var code: Int32
    public var duration: Double
}

public enum ProcessFailure: Error, Equatable, Sendable {
    case cannotStart(Phrase)
    case timedOut(seconds: Double)
    case cancelled

    public var english: String {
        switch self {
        case .cannotStart(let reason): return "cannot start: " + reason.english
        case .timedOut(let seconds): return "timed out after \(Int(seconds)) s"
        case .cancelled: return "cancelled"
        }
    }
}

public enum ProcessRunner {
    public static let maxCapturedBytes = 4_000_000
    static let drainLimit: Double = 1

    private static let ignoreBrokenPipes: Void = { signal(SIGPIPE, SIG_IGN) }()

    public static func run(
        _ request: ProcessRequest, onStart: (RunningProcess) -> Bool = { _ in true }
    ) -> Result<ProcessOutput, ProcessFailure> {
        ignoreBrokenPipes
        let process = Process()
        process.executableURL = URL(fileURLWithPath: request.executable)
        process.arguments = request.arguments
        if let environment = request.environment { process.environment = environment }
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let streams: CapturedStreams
        do { streams = try CapturedStreams(attachingTo: process, request: request) } catch {
            return .failure(.cannotStart(PhraseArgument(error).phrase))
        }
        let startedAt = Date()
        do { try process.run() } catch {
            streams.closeAll()
            return .failure(.cannotStart(PhraseArgument(error).phrase))
        }
        streams.sendInput(request.input)
        let running = RunningProcess(process, killGrace: request.killGrace)
        if !onStart(running) { running.cancel() }
        let finishedInTime = exited.wait(timeout: .now() + request.timeout) == .success
        if !finishedInTime {
            running.expire()
            _ = exited.wait(timeout: .now() + request.killGrace + 2)
        }
        streams.drain(limit: drainLimit)
        if running.wasCancelled { return .failure(.cancelled) }
        if !finishedInTime { return .failure(.timedOut(seconds: request.timeout)) }
        let code =
            process.terminationReason == .uncaughtSignal ? -process.terminationStatus : process.terminationStatus
        return .success(
            ProcessOutput(
                output: streams.output, errors: streams.errors, code: code,
                duration: Date().timeIntervalSince(startedAt)))
    }
}
