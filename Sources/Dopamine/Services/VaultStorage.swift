import Foundation
import CryptoKit
import Security

final class VaultStorage {
    private let service = "fr.0xid.dopamine.vault"
    private let account = "master-key"
    private let fileURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Dopamine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("vault.enc")
    }

    func load() -> VaultPayload? {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let encrypted = try? Data(contentsOf: fileURL),
              let key = loadOrCreateKey(),
              let sealedBox = try? AES.GCM.SealedBox(combined: encrypted),
              let decrypted = try? AES.GCM.open(sealedBox, using: key),
              let payload = try? JSONDecoder().decode(VaultPayload.self, from: decrypted) else {
            return nil
        }
        return payload
    }

    func save(_ payload: VaultPayload) {
        guard let key = loadOrCreateKey(),
              let encoded = try? JSONEncoder().encode(payload),
              let sealed = try? AES.GCM.seal(encoded, using: key),
              let combined = sealed.combined else { return }
        try? combined.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    private func loadOrCreateKey() -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data {
            return SymmetricKey(data: data)
        }

        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: keyData,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(addQuery as CFDictionary, nil)
        return newKey
    }
}
