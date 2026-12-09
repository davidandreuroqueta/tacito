import Foundation

final class CapturedStreams: @unchecked Sendable {
    private let lock = NSLock()
    private var outputData = Data()
    private var errorData = Data()
    private let outputPipe: Pipe?
    private let errorPipe: Pipe?
    private let inputPipe: Pipe?
    private let logFile: FileHandle?
    private let outputEnded = DispatchSemaphore(value: 0)
    private let errorsEnded = DispatchSemaphore(value: 0)

    init(attachingTo process: Process, request: ProcessRequest) throws {
        if let file = request.outputFile {
            let handle = try CapturedStreams.appending(to: file)
            logFile = handle
            outputPipe = nil
            errorPipe = nil
            process.standardOutput = handle
            process.standardError = handle
        } else {
            logFile = nil
            let output = Pipe()
            let errors = Pipe()
            outputPipe = output
            errorPipe = errors
            process.standardOutput = output
            process.standardError = errors
        }
        if request.input != nil {
            let input = Pipe()
            inputPipe = input
            process.standardInput = input
        } else {
            inputPipe = nil
            process.standardInput = FileHandle.nullDevice
        }
        collect(outputPipe, ended: outputEnded) { [weak self] data in self?.outputData.append(data) }
        collect(errorPipe, ended: errorsEnded) { [weak self] data in self?.errorData.append(data) }
    }

    private static func appending(to file: URL) throws -> FileHandle {
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        let header = "--- \(ISO8601DateFormatter().string(from: Date())) ---\n"
        try handle.write(contentsOf: Data(header.utf8))
        return handle
    }

    private func collect(_ pipe: Pipe?, ended: DispatchSemaphore, into append: @escaping @Sendable (Data) -> Void) {
        guard let pipe else { return }
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                ended.signal()
                return
            }
            guard let self else { return }
            self.lock.withLock {
                let room = ProcessRunner.maxCapturedBytes - self.outputData.count - self.errorData.count
                if room > 0 { append(chunk.prefix(room)) }
            }
        }
    }

    func sendInput(_ input: Data?) {
        guard let input, let writer = inputPipe?.fileHandleForWriting else { return }
        DispatchQueue.global(qos: .utility).async {
            try? writer.write(contentsOf: input)
            try? writer.close()
        }
    }

    func drain(limit: Double) {
        let deadline = DispatchTime.now() + limit
        if outputPipe != nil {
            _ = outputEnded.wait(timeout: deadline)
            _ = errorsEnded.wait(timeout: deadline)
        }
        closeAll()
    }

    func closeAll() {
        for pipe in [outputPipe, errorPipe].compactMap({ $0 }) {
            pipe.fileHandleForReading.readabilityHandler = nil
        }
        try? logFile?.close()
    }

    var output: String { lock.withLock { String(decoding: outputData, as: UTF8.self) } }

    var errors: String {
        let text = lock.withLock { String(decoding: errorData, as: UTF8.self) }
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
    }
}
