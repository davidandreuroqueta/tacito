import Foundation

final class LogFile: @unchecked Sendable {
    let path: String
    let maxBytes: Int
    private var handle: FileHandle?

    init(path: String, maxBytes: Int) {
        self.path = path
        self.maxBytes = maxBytes
    }

    var rotatedPath: String { path + ".1" }

    func append(_ line: String) {
        rotateIfFull()
        guard let handle = handle ?? open() else { return }
        try? handle.write(contentsOf: Data(line.utf8))
    }

    private func open() -> FileHandle? {
        let files = FileManager.default
        try? files.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if !files.fileExists(atPath: path) { files.createFile(atPath: path, contents: nil) }
        handle = FileHandle(forWritingAtPath: path)
        _ = try? handle?.seekToEnd()
        return handle
    }

    private func rotateIfFull() {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        guard size >= maxBytes else { return }
        try? handle?.close()
        handle = nil
        try? FileManager.default.removeItem(atPath: rotatedPath)
        try? FileManager.default.moveItem(atPath: path, toPath: rotatedPath)
    }
}
