import Foundation
import CryptoKit
import Security

enum VaultError: Error, Equatable {
    case readFailed
    case writeFailed
    case invalidCiphertext
    case decryptionFailed
    case decodingFailed
    case encodingFailed
    case keyUnavailable(OSStatus)
    case writeBlocked
}

protocol VaultKeyStore {
    func readKey() throws -> SymmetricKey
    func createKey() throws -> SymmetricKey
}

private final class KeychainVaultKeyStore: VaultKeyStore {
    private let service: String
    private let account: String

    init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func readKey() throws -> SymmetricKey {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            let resolved = status == errSecSuccess ? errSecItemNotFound : status
            throw VaultError.keyUnavailable(resolved)
        }
        return SymmetricKey(data: data)
    }

    func createKey() throws -> SymmetricKey {
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = keyData
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        // Default Keychain ACL: the item stays bound to the signing application.
        // A rebuilt ad-hoc binary may prompt once when its signature changes.
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return try readKey()
        }
        guard status == errSecSuccess else {
            throw VaultError.keyUnavailable(status)
        }
        return newKey
    }
}

final class VaultStorage {
    static let service = "com.infinition.dopamine.vault"
    static let account = "master-key"

    private let fileURL: URL
    private let keyStore: VaultKeyStore
    private var cachedKey: SymmetricKey?
    private var loadCompleted = false
    private var writeAllowed = false
    private(set) var loadError: VaultError?

    var hasExistingVault: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    init(fileURL: URL? = nil, keyStore: VaultKeyStore? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Dopamine", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("vault.enc")
        }
        self.keyStore = keyStore ?? KeychainVaultKeyStore(service: Self.service, account: Self.account)
    }

    func load() throws -> VaultPayload? {
        loadCompleted = true
        writeAllowed = false
        loadError = nil

        guard hasExistingVault else {
            writeAllowed = true
            return nil
        }

        do {
            let encrypted: Data
            do {
                encrypted = try Data(contentsOf: fileURL)
            } catch {
                throw VaultError.readFailed
            }
            guard !encrypted.isEmpty else { throw VaultError.invalidCiphertext }

            let key = try existingKey()

            let sealedBox: AES.GCM.SealedBox
            do {
                sealedBox = try AES.GCM.SealedBox(combined: encrypted)
            } catch {
                throw VaultError.invalidCiphertext
            }

            let decrypted: Data
            do {
                decrypted = try AES.GCM.open(sealedBox, using: key)
            } catch {
                throw VaultError.decryptionFailed
            }

            let payload: VaultPayload
            do {
                payload = try JSONDecoder().decode(VaultPayload.self, from: decrypted)
            } catch {
                throw VaultError.decodingFailed
            }

            writeAllowed = true
            return payload
        } catch let error as VaultError {
            loadError = error
            throw error
        } catch {
            loadError = .decryptionFailed
            throw VaultError.decryptionFailed
        }
    }

    func save(_ payload: VaultPayload) throws {
        guard loadCompleted, writeAllowed else {
            throw VaultError.writeBlocked
        }

        let encoded: Data
        do {
            encoded = try JSONEncoder().encode(payload)
        } catch {
            throw VaultError.encodingFailed
        }

        let key = try currentOrCreatedKey()

        let combined: Data
        do {
            let sealed = try AES.GCM.seal(encoded, using: key)
            guard let sealedCombined = sealed.combined else {
                throw VaultError.encodingFailed
            }
            combined = sealedCombined
        } catch let error as VaultError {
            throw error
        } catch {
            throw VaultError.encodingFailed
        }

        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try combined.write(to: fileURL, options: [.atomic])
        } catch {
            throw VaultError.writeFailed
        }
    }

    private func existingKey() throws -> SymmetricKey {
        if let cachedKey { return cachedKey }
        let key = try keyStore.readKey()
        cachedKey = key
        return key
    }

    private func currentOrCreatedKey() throws -> SymmetricKey {
        if let cachedKey { return cachedKey }
        do {
            let key = try keyStore.readKey()
            cachedKey = key
            return key
        } catch VaultError.keyUnavailable(let status) where status == errSecItemNotFound {
            guard !hasExistingVault else {
                throw VaultError.keyUnavailable(status)
            }
            let key = try keyStore.createKey()
            cachedKey = key
            return key
        }
    }
}
