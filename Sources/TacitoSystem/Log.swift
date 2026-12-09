import Foundation
import TacitoCore

public enum Log {
    public static let path = NSString(string: "~/Library/Logs/Tacito/tacito.log").expandingTildeInPath
    public static let maxBytes = 5_000_000
    private static let sink = LogSink()

    public static var isOpen: Bool { sink.isOpen }

    public static func open(path: String = Log.path) { sink.open(LogFile(path: path, maxBytes: maxBytes)) }

    public static func write(_ message: String) { sink.write(message) }

    public static func flush() { sink.flush() }
}

final class LogSink: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tacito.log")
    private let lock = NSLock()
    private var file: LogFile?
    private let timestamp = FolderNames.fixedFormat("yyyy-MM-dd HH:mm:ss")

    var isOpen: Bool { lock.withLock { file != nil } }

    func open(_ file: LogFile) { lock.withLock { self.file = file } }

    func write(_ message: String) {
        guard let file = lock.withLock({ self.file }) else { return }
        let line = timestamp.string(from: Date()) + " " + message + "\n"
        queue.async {
            FileHandle.standardError.write(Data(line.utf8))
            file.append(line)
        }
    }

    func flush() { queue.sync {} }
}
