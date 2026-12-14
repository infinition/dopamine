import Foundation
import CryptoKit
import Security
import LocalAuthentication

final class VaultStorage {
    private let service = "com.infinition.dopamine.vault"
    private let account = "master-key"
    private let fileURL: URL
    private var cachedKey: SymmetricKey?

    var hasExistingVault: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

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

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func loadOrCreateKey() -> SymmetricKey? {
        if let cachedKey {
            return cachedKey
        }

        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            let key = SymmetricKey(data: data)
            cachedKey = key
            migrateAccessIfNeeded(keyData: data)
            return key
        }
        // Access denied or locked keychain: never replace an existing vault key.
        guard status == errSecItemNotFound else {
            return nil
        }
        // A vault file without a key cannot be recovered by generating a new key.
        guard !hasExistingVault else {
            return nil
        }

        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = keyData
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if let access = makeOpenAccess() {
            addQuery[kSecAttrAccess as String] = access
        }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess || addStatus == errSecDuplicateItem else {
            return nil
        }
        cachedKey = newKey
        return newKey
    }

    /// Ad-hoc signatures change on every build. The key item is created with an
    /// open access control so a rebuilt app can read it without a Keychain prompt.
    private func makeOpenAccess() -> SecAccess? {
        var access: SecAccess?
        let status = SecAccessCreate(service as CFString, nil, &access)
        return status == errSecSuccess ? access : nil
    }

    /// Replaces a legacy signature-bound key item once access has been granted.
    private func migrateAccessIfNeeded(keyData: Data) {
        let context = LAContext()
        context.interactionNotAllowed = true
        var checkQuery = baseQuery
        checkQuery[kSecReturnData as String] = true
        checkQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        checkQuery[kSecUseAuthenticationContext as String] = context
        var checkResult: AnyObject?
        if SecItemCopyMatching(checkQuery as CFDictionary, &checkResult) == errSecSuccess {
            return
        }

        let deleteStatus = SecItemDelete(baseQuery as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            return
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = keyData
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if let access = makeOpenAccess() {
            addQuery[kSecAttrAccess as String] = access
        }
        _ = SecItemAdd(addQuery as CFDictionary, nil)
    }
}
