import Foundation

public struct BriefRuns: Sendable {
    public struct Finish: Equatable, Sendable {
        public var current: Bool
        public var clearFile: Bool
    }

    private var latest: [String: Int] = [:]
    private var running: [String: Int] = [:]
    private var staleOnDisk: Set<String> = []

    public init() {}

    public func isRunning(_ folder: String) -> Bool { (running[folder] ?? 0) > 0 }

    public mutating func launch(_ folder: String) -> Int {
        running[folder, default: 0] += 1
        latest[folder, default: 0] += 1
        return latest[folder] ?? 0
    }

    public mutating func supersede(_ folder: String) {
        latest[folder, default: 0] += 1
    }

    public mutating func finish(_ folder: String, run: Int, succeeded: Bool) -> Finish {
        running[folder] = max(0, (running[folder] ?? 0) - 1)
        let current = run == latest[folder]
        if succeeded && current { staleOnDisk.remove(folder) }
        if succeeded && !current { staleOnDisk.insert(folder) }
        let clear = !isRunning(folder) && staleOnDisk.contains(folder)
        if clear { staleOnDisk.remove(folder) }
        if !isRunning(folder) { running.removeValue(forKey: folder) }
        return Finish(current: current, clearFile: clear)
    }
}
