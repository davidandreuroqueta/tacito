import Foundation

public final class RunningProcess: @unchecked Sendable {
    private let process: Process
    private let killGrace: Double
    private let lock = NSLock()
    private var cancelled = false

    init(_ process: Process, killGrace: Double) {
        self.process = process
        self.killGrace = killGrace
    }

    public var identifier: Int32 { process.processIdentifier }

    var wasCancelled: Bool { lock.withLock { cancelled } }

    public func cancel() {
        lock.withLock { cancelled = true }
        expire()
    }

    func expire() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + killGrace) { [process] in
            guard process.isRunning else { return }
            kill(pid, SIGKILL)
        }
    }
}
