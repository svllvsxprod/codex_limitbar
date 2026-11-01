import Foundation
import Security

struct CreditCredentialStore: CreditCredentialStoring {
    private let namespace: String
    init(namespace: String = "local.svllvsx.codex-limitbar.credits") { self.namespace = namespace }

    private func query(_ service: CreditService) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: namespace,
         kSecAttrAccount as String: service.rawValue]
    }

    func load(_ service: CreditService) throws -> String? {
        var request = query(service)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw CreditFailure.keychain }
        return key
    }

    func save(_ key: String, for service: CreditService) throws {
        let data = Data(key.utf8)
        let request = query(service)
        let status = SecItemUpdate(request as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw CreditFailure.keychain }
        var addition = request
        addition[kSecValueData as String] = data
        addition[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addition[kSecAttrSynchronizable as String] = false
        guard SecItemAdd(addition as CFDictionary, nil) == errSecSuccess else { throw CreditFailure.keychain }
    }

    func delete(_ service: CreditService) throws {
        let status = SecItemDelete(query(service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CreditFailure.keychain }
    }
}
