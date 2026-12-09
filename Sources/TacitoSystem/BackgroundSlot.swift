import Foundation

public protocol CancellableJob: AnyObject {
    func cancel()
}

extension RunningProcess: CancellableJob {}

public final class BackgroundSlot<Job: CancellableJob>: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Job?
    private var generation = 0

    public init() {}

    public var ticket: Int { lock.withLock { generation } }

    public var running: Job? { lock.withLock { current } }

    public func register(_ job: Job, ticket: Int) -> Bool {
        lock.withLock {
            guard ticket == generation else { return false }
            current = job
            return true
        }
    }

    public func finished(_ job: Job) {
        lock.withLock {
            if current === job { current = nil }
        }
    }

    public func cancelAll() {
        lock.withLock { () -> Job? in
            generation += 1
            return current
        }?.cancel()
    }
}
