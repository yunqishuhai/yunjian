import Foundation

struct Challenge: Error, Identifiable {
    let id = UUID()
    let session: String
    let v4: Bool
    let options: String
    init(_ raw: String) throws {
        guard raw.utf8.count <= 32768, let root = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Object else { throw Failure.malformed }
        let data = root.object("data")
        func checked(_ value: String, _ pattern: String = "^[A-Za-z0-9_-]{1,256}\\z") throws -> String {
            guard value.range(of: pattern, options: .regularExpression) != nil else { throw Failure.malformed }
            return value
        }
        session = try checked(root.str("session_id"), "^[A-Za-z0-9_.:-]{1,256}\\z")
        v4 = data["use_v4"] as? Bool == true || data["captcha_id"] != nil || (data["risk_type"] != nil && data.str("challenge").isEmpty)
        var config: Object = ["product": "popup"]
        if v4 {
            config["captchaId"] = try checked(data.str("captcha_id").isEmpty ? data.str("gt") : data.str("captcha_id"))
            config["language"] = "zho"
            config["protocol"] = "https://"
            config["userInfo"] = "{\"session_id\":\"\(session)\"}"
            if !data.str("risk_type").isEmpty { config["riskType"] = try checked(data.str("risk_type")) }
        } else {
            config["gt"] = try checked(data.str("gt"))
            config["challenge"] = try checked(data.str("challenge"))
            config["offline"] = false
            config["new_captcha"] = true
            config["https"] = true
            config["lang"] = "zh-cn"
        }
        options = String(decoding: try config.encoded(), as: UTF8.self)
    }
    func header(_ result: String) throws -> String {
        guard result.utf8.count <= 16384, let proof = try JSONSerialization.jsonObject(with: Data(result.utf8)) as? Object else { throw Failure.malformed }
        let keys = v4 ? ["captcha_id","lot_number","pass_token","gen_time","captcha_output"] :
            ["geetest_challenge","geetest_validate","geetest_seccode"]
        var clean: Object = [:]
        for key in keys {
            let value = try proof.required(key)
            guard value.count <= 8192, value.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.malformed }
            clean[key] = value
        }
        return session + ";" + (try clean.encoded()).base64EncodedString()
    }
}
