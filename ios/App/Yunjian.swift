import SwiftUI
import Security

enum Vault {
    static var query: Object {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:Bundle.main.bundleIdentifier ?? "Yunjian",
         kSecAttrAccount as String:"current"]
    }
    static func load() throws -> Account? {
        var search = query
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure.storage }
        return try JSONDecoder().decode(Account.self, from: data)
    }
    static func save(_ value: Account?) throws {
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.storage }
            return
        }
        let attrs: Object = [kSecValueData as String: try JSONEncoder().encode(value),
                             kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemAdd(query.merging(attrs) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            guard SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecSuccess else { throw Failure.storage }
        } else if status != errSecSuccess { throw Failure.storage }
    }
}

@main
struct Yunjian: App {
    @Environment(\.scenePhase) private var phase
    @State private var account: Account?
    @State private var ready = false
    @State private var error = false

    private func change(_ value: Account?) {
        do {
            try Vault.save(value)
            account = value
        } catch { self.error = true }
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if !ready {
                    ProgressView().task {
                        do { account = try Vault.load() }
                        catch { self.error = true }
                        ready = true
                    }
                } else if let account {
                    Conversations(client: Client(account)) { change(nil) }
                } else {
                    Login { change($0) }
                }
            }
            .tint(.blue)
            .overlay { if phase == .background { Color(uiColor: .systemBackground).ignoresSafeArea() } }
            .alert("无法访问钥匙串，请解锁后重试", isPresented: $error) { Button("好") {} }
        }
    }
}
