import Foundation

enum Reading {
    static func remarkKey(account: String, chat: String) -> String {
        "remark.\(account.utf8.count).\(account).\(chat)"
    }
    static func clean(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
    }
    enum Lookup: Equatable { case found(String), earlier, empty }
    // Messages are sorted oldest first. Finish the boundary day before selecting its first message.
    static func lookup(_ messages: [Message], day: DateInterval, hasMore: Bool) -> Lookup {
        let first = messages.first { $0.date != nil }?.date
        if hasMore && (first ?? .distantFuture) > day.start { return .earlier }
        guard let hit = messages.first(where: { message in
            guard let date = message.date else { return false }
            return date >= day.start && date < day.end
        }) else { return .empty }
        return .found(hit.id)
    }
}
