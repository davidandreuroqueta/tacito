import Foundation
import TacitoCore

public enum MeetingLock {
    public static let fileName = MeetingFiles.meetingLock
    public static let defaultWait: TimeInterval = 10
    static let poll: TimeInterval = 0.05

    public struct Busy: LocalizedError {
        public let path: String
        public let waited: TimeInterval
        public var errorDescription: String? {
            L10n.text("The pipeline is still writing this meeting; try again in a moment")
        }
    }

    public struct Unavailable: LocalizedError {
        public let path: String
        public let code: Int32
        public var errorDescription: String? { L10n.text("I could not lock the meeting folder") + " (\(code))" }
    }

    public static func holding<T>(
        _ folder: URL, wait: TimeInterval = defaultWait, _ body: () throws -> T
    ) throws -> T {
        let path = folder.appendingPathComponent(fileName).path
        let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw Unavailable(path: path, code: errno) }
        defer { Darwin.close(descriptor) }
        let started = Date()
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard code == EWOULDBLOCK || code == EINTR else { throw Unavailable(path: path, code: code) }
            let waited = Date().timeIntervalSince(started)
            guard waited < wait else { throw Busy(path: path, waited: waited) }
            Thread.sleep(forTimeInterval: min(poll, wait - waited))
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    public static func inBackground(
        on queue: DispatchQueue = .global(qos: .userInitiated), _ work: @escaping @Sendable () throws -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try work()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
