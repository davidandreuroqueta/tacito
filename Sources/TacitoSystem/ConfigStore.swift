import Foundation
import TacitoCore

public final class ConfigStore {
    public private(set) var current: Config
    public private(set) var problem: ConfigProblem?
    private let load: (Config) -> ConfigReading

    public init(load: @escaping (Config) -> ConfigReading = { Config.load(fallback: $0) }) {
        self.load = load
        let reading = load(.default)
        current = reading.config
        problem = reading.problem
        if let problem = reading.problem { Log.write("config: \(problem.english)") }
    }

    public func reload() {
        let reading = load(current)
        current = reading.config
        guard reading.problem != problem else { return }
        problem = reading.problem
        Log.write("config: " + (reading.problem?.english ?? "valid again"))
    }
}
