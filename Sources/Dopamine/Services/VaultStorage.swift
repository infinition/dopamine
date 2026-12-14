import Foundation
import CryptoKit
import Security

final class VaultStorage {
    private let service = "com.infinition.dopamine.vault"
    private let account = "master-key"
    private let fileURL: URL
    private var cachedKey: SymmetricKey?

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
        try? combined.write(to: fileURL, options: [.atomic])
    }

    private func loadOrCreateKey() -> SymmetricKey? {
        if let cachedKey {
            return cachedKey
        }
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
            let key = SymmetricKey(data: data)
            cachedKey = key
            return key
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
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            return nil
        }
        cachedKey = newKey
        return newKey
    }
}
