import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class PipelineCommands {
    enum QueueKind { case brief, after, read, ask }

    private let invocation: () -> PipelineInvocation
    private let briefQueue = DispatchQueue(label: "tacito.commands.brief", qos: .utility)
    private let afterQueue = DispatchQueue(label: "tacito.commands.after", qos: .userInitiated)
    private let readQueue = DispatchQueue(label: "tacito.commands.read", qos: .userInitiated)
    private let askQueue = DispatchQueue(label: "tacito.commands.ask", qos: .userInitiated, attributes: .concurrent)
    private let writeQueue = DispatchQueue(label: "tacito.commands.write", qos: .utility)

    init(invocation: @escaping () -> PipelineInvocation) { self.invocation = invocation }

    private func queue(_ kind: QueueKind) -> DispatchQueue {
        switch kind {
        case .brief: return briefQueue
        case .after: return afterQueue
        case .read: return readQueue
        case .ask: return askQueue
        }
    }

    func run<T: Sendable>(
        _ name: String, _ arguments: [String], queue kind: QueueKind, timeout: Double,
        input: Data? = nil, interpret: @escaping @Sendable (ProcessOutput) -> Result<T, CommandFailure>,
        then deliver: @escaping @MainActor @Sendable (Result<T, CommandFailure>) -> Void
    ) {
        let invocation = invocation()
        let request = invocation.request(arguments, timeout: timeout, input: input)
        queue(kind).async {
            let result = invocation.command(name, request, interpret: interpret)
            DispatchQueue.main.async { deliver(result) }
        }
    }

    func decoded<T: Decodable & Sendable>(
        _ kind: T.Type, _ name: String, _ arguments: [String], queue: QueueKind = .after,
        timeout: Double = After.budget, input: Data? = nil,
        then deliver: @escaping @MainActor @Sendable (Result<T, CommandFailure>) -> Void
    ) {
        run(
            name, arguments, queue: queue, timeout: timeout, input: input,
            interpret: { PipelineCommand.parse(T.self, output: $0.output, code: $0.code) }, then: deliver)
    }

    func brief(
        _ event: BriefEvent, folder: URL,
        then deliver: @escaping @MainActor @Sendable (Result<Brief, CommandFailure>) -> Void
    ) {
        let arguments = Before.arguments(event, folder: folder.path, timeZone: .current)
        run(
            "brief", arguments, queue: .brief, timeout: Before.budget,
            interpret: { Before.parse(output: $0.output, code: $0.code) }, then: deliver)
    }

    func person(
        _ name: String, then deliver: @escaping @MainActor @Sendable (Result<PersonProfile, CommandFailure>) -> Void
    ) {
        run(
            "person", ["mcp"], queue: .read, timeout: People.budget,
            input: Data(People.mcpRequest(name: name).utf8),
            interpret: { People.parseMCP($0.output) }, then: deliver)
    }

    func list(
        _ count: Int, then deliver: @escaping @MainActor @Sendable (Result<[SearchResult], CommandFailure>) -> Void
    ) {
        meetings("list", ["list", "--json", "-n", String(count)], timeout: PipelineBudget.list, then: deliver)
    }

    func search(
        _ query: String, then deliver: @escaping @MainActor @Sendable (Result<[SearchResult], CommandFailure>) -> Void
    ) {
        meetings("search", ["search", "--json", query], timeout: PipelineBudget.search, then: deliver)
    }

    func reindex(
        _ name: String, _ arguments: [String], timeout: Double,
        then deliver: @escaping @MainActor @Sendable (Result<Void, CommandFailure>) -> Void
    ) {
        let invocation = invocation()
        let request = invocation.request(arguments, timeout: timeout)
        writeQueue.async {
            let result = invocation.command(name, request) { output in
                output.code == 0
                    ? .success(()) : .failure(CommandFailure(L10n.phrase("code %d: %@", output.code, output.errors)))
            }
            DispatchQueue.main.async { deliver(result) }
        }
    }

    private func meetings(
        _ name: String, _ arguments: [String], timeout: Double,
        then deliver: @escaping @MainActor @Sendable (Result<[SearchResult], CommandFailure>) -> Void
    ) {
        run(
            name, arguments, queue: .read, timeout: timeout,
            interpret: { output in
                guard
                    let found = PipelineCommand.read(
                        [SearchResult].self, Data(output.output.utf8), maxBytes: PipelineCommand.maxOutput)
                else {
                    return .failure(
                        CommandFailure(L10n.phrase("%@ did not return a list (code %d)", name, output.code)))
                }
                return .success(found)
            },
            then: deliver)
    }
}
