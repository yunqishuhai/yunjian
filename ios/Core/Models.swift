import Foundation

typealias Object = [String: Any]
enum Failure: LocalizedError {
    case malformed, storage, rejected(Int), unconfirmed
    var errorDescription: String? {
        switch self {
        case .malformed: return "数据格式有变化，请稍后重试"
        case .storage: return "无法访问钥匙串，请解锁后重试"
        case .rejected(-100), .rejected(10001): return "登录已失效，请退出后重新登录"
        case .rejected(-3501): return "二维码已过期，请重新生成"
        case .rejected(-3102): return "安全验证未通过，请重新获取验证码"
        case .rejected(let code): return "请求未成功（\(code)）"
        case .unconfirmed: return "发送结果待确认，请先刷新核对，避免重复发送"
        }
    }
}
extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String {
        if let number = self[key] as? NSNumber { return number.stringValue }
        return self[key] as? String ?? ""
    }
    func object(_ key: String) -> Object {
        if let value = self[key] as? Object { return value }
        return (try? JSONSerialization.jsonObject(with: Data(str(key).utf8)) as? Object) ?? [:]
    }
    func required(_ key: String) throws -> String {
        guard !str(key).isEmpty else { throw Failure.malformed }
        return str(key)
    }
    func encoded() throws -> Data {
        try JSONSerialization.data(withJSONObject: self, options: [.withoutEscapingSlashes])
    }
}

struct Account: Codable {
    let uid, mid, token, device: String
    init(_ data: Object, device: String, qr: Bool) throws {
        let user = data.object("user_info")
        uid = try user.required("aid")
        mid = try user.required("mid")
        let candidates = qr ? (data["tokens"] as? [Object] ?? []).filter { $0.str("token_type") == "1" } : [data.object("token")]
        guard candidates.count == 1, ["","1"].contains(candidates[0].str("token_type")) else { throw Failure.malformed }
        token = try candidates[0].required("token")
        self.device = device
        guard [uid, mid, token].allSatisfy({ $0.rangeOfCharacter(from: CharacterSet(charactersIn: ";").union(.controlCharacters)) == nil }) else { throw Failure.malformed }
    }
}

struct Chat: Identifiable, Hashable {
    let id, name, preview: String
    let unread: Int
    let date: Date?
    let avatar: URL?
    init(_ row: Object) throws {
        id = try row.required("chat_id")
        let user = row.object("target")
        name = (try? user.required("nickname")) ?? "米游社用户"
        let url = URL(string: user.str("avatar_url"))
        avatar = url?.scheme == "https" ? url : nil
        unread = Int(row.str("unread_count")) ?? 0
        let latest = Message(row.object("latest_message"))
        preview = latest.id.isEmpty ? "" : latest.text
        date = latest.date
    }
}

struct Message: Identifiable {
    let id, sender, text, local: String
    let date: Date?
    init(_ row: Object) {
        id = row.str("message_id")
        local = row.str("local_id")
        sender = row.str("sender_id")
        var seconds = Double(row.str("send_time")) ?? 0
        if !seconds.isFinite { seconds = 0 }
        while seconds > 99_999_999_999 { seconds /= 1000 }
        date = seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
        switch row.str("message_type") {
        case "9": text = (try? row.object("message_content").required("text")) ?? "[富文本消息]"
        case "1", "2": text = row.str("message_content")
        case "3": text = "[图片]"
        case "7": text = "[帖子分享]"
        case "8": text = "[自定义表情]"
        default: text = "[暂不支持的消息]"
        }
    }
    static func outgoing(_ text: String, chat: String, local: String) throws -> Object {
        let content: Object = ["text": text, "entities": []]
        return ["message_type": 9, "chat_id": chat, "local_id": local,
                "message_content": String(decoding: try content.encoded(), as: UTF8.self)]
    }
    static func merged(_ current: [Message], _ new: [Message]) -> [Message] {
        var seen = Set<String>()
        return (new + current).filter { !$0.id.isEmpty && seen.insert($0.id).inserted }.sorted {
            if $0.date == $1.date { return $0.id.compare($1.id, options: .numeric) == .orderedAscending }
            return ($0.date ?? .distantPast) < ($1.date ?? .distantPast)
        }
    }
}

struct Page {
    let rows: [Object]
    let next: String?
    init(_ data: Object, cursor: String) throws {
        guard let list = data["list"] as? [Object] else { throw Failure.malformed }
        rows = list
        let value = data.str("last_id")
        next = data["is_last"] as? Bool == true || list.isEmpty || value.isEmpty || value == cursor ? nil : value
    }
}
