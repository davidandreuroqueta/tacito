import Foundation

public struct UsageTotals: Decodable, Equatable, Sendable {
    public var calls: Int
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var costUSD: Double?
    public var seconds: Double?

    enum CodingKeys: String, CodingKey {
        case calls, seconds
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case costUSD = "cost_usd"
    }

    public init(calls: Int, inputTokens: Int?, outputTokens: Int?, costUSD: Double?, seconds: Double?) {
        self.calls = calls
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUSD = costUSD
        self.seconds = seconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        calls = (try? container.decodeIfPresent(Int.self, forKey: .calls)) ?? 0
        inputTokens = (try? container.decodeIfPresent(Int.self, forKey: .inputTokens)) ?? nil
        outputTokens = (try? container.decodeIfPresent(Int.self, forKey: .outputTokens)) ?? nil
        costUSD = (try? container.decodeIfPresent(Double.self, forKey: .costUSD)) ?? nil
        seconds = (try? container.decodeIfPresent(Double.self, forKey: .seconds)) ?? nil
    }
}

public struct UsageReport: Decodable, Equatable, Sendable {
    public var since: String
    public var calls: Int
    public var byRole: [String: UsageTotals]
    public var byProvider: [String: UsageTotals]
    public var total: UsageTotals

    enum CodingKeys: String, CodingKey {
        case since, calls, total
        case byRole = "by_role"
        case byProvider = "by_provider"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        since = (try? container.decodeIfPresent(String.self, forKey: .since)) ?? ""
        calls = (try? container.decodeIfPresent(Int.self, forKey: .calls)) ?? 0
        byRole = (try? container.decodeIfPresent([String: UsageTotals].self, forKey: .byRole)) ?? [:]
        byProvider = (try? container.decodeIfPresent([String: UsageTotals].self, forKey: .byProvider)) ?? [:]
        total =
            (try? container.decodeIfPresent(UsageTotals.self, forKey: .total))
            ?? UsageTotals(calls: calls, inputTokens: nil, outputTokens: nil, costUSD: nil, seconds: nil)
    }
}
