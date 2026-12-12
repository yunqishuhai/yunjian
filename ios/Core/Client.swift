import Foundation
import Security
import CryptoKit

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Client {
    private static let network: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    static let profile: Object = {
        guard let url = Bundle.main.url(forResource: "protocol", withExtension: "properties"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var values: Object = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2 { values[String(parts[0])] = String(parts[1]) }
        }
        return values
    }()
    let device: String
    let account: Account?
    init(_ account: Account? = nil) {
        self.account = account
        device = account?.device ?? UUID().uuidString.lowercased()
    }

    private func ds(_ body: Data?) throws -> String {
        let time = Int(Date().timeIntervalSince1970)
        let nonce = body == nil ? String(UUID().uuidString.lowercased().prefix(6)) : String(Int.random(in: 100000...200000))
        let salt = try body == nil ? Self.profile.required("bbs.ds.salt") : "xV8v4Qu54lUKrEYFZkJhB8cuOh9Asafs"
        var input = "salt=\(salt)&t=\(time)&r=\(nonce)"
        if let body { input += "&b=\(String(decoding: body, as: UTF8.self))&q=" }
        let digest = Insecure.MD5.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(time),\(nonce),\(digest)"
    }

    private func call(_ path: String, query: [String:String] = [:], body: Object? = nil, proof: String = "") async throws -> Object {
        let passport = path.hasPrefix("account/")
        let qr = passport && path.contains("QRLogin")
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = passport ? "passport-api.mihoyo.com" : "bbs-api.miyoushe.com"
        parts.path = "/" + path
        if !query.isEmpty { parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = parts.url else { throw Failure.malformed }
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try body.encoded()
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let version = try Self.profile.required("bbs.app.version")
        var headers = ["User-Agent":"Yunjian/0.1 (iOS)", "Referer":"https://app.mihoyo.com",
            "x-rpc-device_id":device, "x-rpc-app_id":"bll8iq97cem8", "x-rpc-client_type": qr ? "3" : "2",
            "x-rpc-app_version":qr ? "2.90.1" : version, "x-rpc-device_name":"Yunjian",
            "x-rpc-device_model":"iPhone", "x-rpc-sys_version":ProcessInfo.processInfo.operatingSystemVersionString]
        if passport {
            headers["x-rpc-sdk_version"] = "2.90.1"
            headers["x-rpc-account_version"] = "2.90.1"
            headers["x-rpc-game_biz"] = "bbs_cn"
            if qr { headers["DS"] = try ds(request.httpBody) }
            if !proof.isEmpty { headers["x-rpc-aigis"] = proof }
        } else {
            guard let account else { throw Failure.storage }
            headers["DS"] = try ds(nil)
            headers["Cookie"] = "stuid=\(account.uid);stoken=\(account.token);mid=\(account.mid);"
        }
        for (key,value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (bytes, response) = try await Self.network.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let result = try JSONSerialization.jsonObject(with: bytes) as? Object,
              let code = Int(result.str("retcode")) else { throw Failure.malformed }
        if code != 0 {
            if passport, !qr, let raw = http.value(forHTTPHeaderField: "x-rpc-aigis"), let challenge = try? Challenge(raw) {
                throw challenge
            }
            throw Failure.rejected(code)
        }
        return result.object("data")
    }

    static func encrypted(_ value: String) throws -> String {
        let attributes = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA, kSecAttrKeyClass as String:kSecAttrKeyClassPublic]
        guard let bytes = Data(base64Encoded: "MIGJAoGBAMO96R08wc3cBiGb++S0lP5gmvtwjkNyw0qp2zHkNlfSAO5YW4iPN3AG62shg82ZEnUbzJsMgXugNbZ4Smbmwxsv3Oz0TFcJ2+qufnWoQtuqPRfG0xMiloIcVIjnQ98+lMVX1e3+GbJXCiSg5cWUASAKf5AKAaznZsWhgy3KL7ERAgMBAAE="),
              let key = SecKeyCreateWithData(bytes as CFData, attributes as CFDictionary, nil),
              let result = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(value.utf8) as CFData, nil)
        else { throw Failure.malformed }
        return (result as Data).base64EncodedString()
    }

    func sms(phone: String, proof: String) async throws -> (String, Int) {
        let data = try await call("account/ma-cn-verifier/verifier/createLoginCaptcha",
            body: ["area_code": Self.encrypted("+86"), "mobile": Self.encrypted(phone)], proof: proof)
        return (try data.required("action_type"), min(600,max(1,Int(data.str("countdown")) ?? 60)))
    }
    func login(phone: String, code: String, action: String, proof: String) async throws -> Account {
        let data = try await call("account/ma-cn-passport/app/loginByMobileCaptcha",
            body: ["area_code": Self.encrypted("+86"), "mobile": Self.encrypted(phone), "captcha": code, "action_type": action], proof: proof)
        return try Account(data, device: device, qr: false)
    }
    func qr() async throws -> (String, String) {
        let data = try await call("account/ma-cn-passport/app/createQRLogin", body: [:])
        guard let url = URL(string: data.str("url")), url.scheme == "https", url.user == nil,
              ["user.mihoyo.com","user.miyoushe.com"].contains(url.host ?? "") else { throw Failure.malformed }
        return (try data.required("ticket"), url.absoluteString)
    }
    func status(_ ticket: String) async throws -> (String, Account?) {
        let data = try await call("account/ma-cn-passport/app/queryQRLoginStatus", body: ["ticket":ticket])
        let state = try data.required("status")
        return (state, state == "Confirmed" ? try Account(data, device: device, qr: true) : nil)
    }
    func chats() async throws -> [Chat] {
        var chats = [Chat]()
        var cursor = ""
        var seen = Set<String>()
        for _ in 0..<20 {
            let data = try await call("chat/api/getChatList", query: ["size":"30","last_id":cursor])
            let page = try Page(data, cursor: cursor)
            chats += try page.rows.map(Chat.init).filter { seen.insert($0.id).inserted }
            guard let next = page.next else { break }
            cursor = next
        }
        return chats
    }
    func history(_ chat: String, cursor: String) async throws -> Page {
        let data = try await call("chat/api/getMessageList", query: ["chat_id":chat,"fetch_type":"2","last_id":cursor,"size":"30"])
        return try Page(data, cursor: cursor)
    }
    func read(_ chat: String) async throws {
        _ = try await call("chat/api/clearChatUnread", body:["chat_id":chat])
    }
    func send(_ text: String, chat: String, local: String) async throws -> Message {
        let row = try await call("chat/api/sendMessage", body: Message.outgoing(text, chat: chat, local: local)).object("message")
        let message = Message(row)
        guard !message.id.isEmpty, ["",chat].contains(row.str("chat_id")), ["",local].contains(message.local)
        else { throw Failure.unconfirmed }
        return message
    }
}
