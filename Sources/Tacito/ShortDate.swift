import TacitoCore

enum ShortDate {
    static func of(_ date: String?) -> String? { date.flatMap { After.taskDate(String($0.prefix(10))) } }
}
