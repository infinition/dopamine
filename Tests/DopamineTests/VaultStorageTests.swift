import XCTest
import CryptoKit
@testable import Dopamine

private final class InMemoryVaultKeyStore: VaultKeyStore {
    var key: SymmetricKey?
    var createdCount = 0

    init(key: SymmetricKey? = nil) {
        self.key = key
    }

    func readKey() throws -> SymmetricKey {
        guard let key else {
            throw VaultError.keyUnavailable(errSecItemNotFound)
        }
        return key
    }

    func createKey() throws -> SymmetricKey {
        let newKey = SymmetricKey(size: .bits256)
        key = newKey
        createdCount += 1
        return newKey
    }
}

final class VaultStorageTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DopamineVaultTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private var vaultURL: URL {
        directory.appendingPathComponent("vault.enc")
    }

    func testFreshVaultRoundTrips() throws {
        let keyStore = InMemoryVaultKeyStore()
        let storage = VaultStorage(fileURL: vaultURL, keyStore: keyStore)

        XCTAssertNil(try storage.load())
        XCTAssertEqual(keyStore.createdCount, 0)

        let payload = VaultPayload(
            notes: [StickyNote(title: "Hello", body: "World")],
            settings: AppSettings()
        )
        try storage.save(payload)

        XCTAssertTrue(storage.hasExistingVault)
        XCTAssertEqual(keyStore.createdCount, 1)

        let reopened = VaultStorage(fileURL: vaultURL, keyStore: keyStore)
        let loaded = try reopened.load()
        XCTAssertEqual(loaded?.notes.first?.title, "Hello")
        XCTAssertEqual(loaded?.notes.first?.body, "World")
    }

    func testDecodingFailureBlocksWritesAndPreservesFile() throws {
        let key = SymmetricKey(size: .bits256)
        let keyStore = InMemoryVaultKeyStore(key: key)
        let sealed = try AES.GCM.seal(Data("not-json".utf8), using: key)
        try XCTUnwrap(sealed.combined).write(to: vaultURL)

        let storage = VaultStorage(fileURL: vaultURL, keyStore: keyStore)
        XCTAssertThrowsError(try storage.load()) { error in
            XCTAssertEqual(error as? VaultError, .decodingFailed)
        }
        XCTAssertEqual(storage.loadError, .decodingFailed)

        let before = try Data(contentsOf: vaultURL)
        let replacement = VaultPayload(notes: [StickyNote(title: "Replacement")], settings: AppSettings())
        XCTAssertThrowsError(try storage.save(replacement)) { error in
            XCTAssertEqual(error as? VaultError, .writeBlocked)
        }
        XCTAssertEqual(try Data(contentsOf: vaultURL), before)
    }

    func testDecryptionFailureBlocksWrites() throws {
        let firstStore = InMemoryVaultKeyStore(key: SymmetricKey(size: .bits256))
        let first = VaultStorage(fileURL: vaultURL, keyStore: firstStore)
        XCTAssertNil(try first.load())
        try first.save(VaultPayload(notes: [StickyNote(title: "Existing")], settings: AppSettings()))
        let before = try Data(contentsOf: vaultURL)

        let wrongStore = InMemoryVaultKeyStore(key: SymmetricKey(size: .bits256))
        let second = VaultStorage(fileURL: vaultURL, keyStore: wrongStore)
        XCTAssertThrowsError(try second.load()) { error in
            XCTAssertEqual(error as? VaultError, .decryptionFailed)
        }
        XCTAssertThrowsError(
            try second.save(VaultPayload(notes: [], settings: AppSettings()))
        ) { error in
            XCTAssertEqual(error as? VaultError, .writeBlocked)
        }
        XCTAssertEqual(try Data(contentsOf: vaultURL), before)
    }

    func testMissingKeyTreatsExistingVaultAsUnreadable() throws {
        try Data([1, 2, 3, 4]).write(to: vaultURL)
        let storage = VaultStorage(fileURL: vaultURL, keyStore: InMemoryVaultKeyStore())
        XCTAssertThrowsError(try storage.load()) { error in
            XCTAssertEqual(error as? VaultError, .keyUnavailable(errSecItemNotFound))
        }
        XCTAssertThrowsError(
            try storage.save(VaultPayload(notes: [], settings: AppSettings()))
        ) { error in
            XCTAssertEqual(error as? VaultError, .writeBlocked)
        }
        XCTAssertEqual(try Data(contentsOf: vaultURL), Data([1, 2, 3, 4]))
    }

    func testSaveBeforeLoadIsBlocked() {
        let storage = VaultStorage(fileURL: vaultURL, keyStore: InMemoryVaultKeyStore())
        XCTAssertThrowsError(
            try storage.save(VaultPayload(notes: [], settings: AppSettings()))
        ) { error in
            XCTAssertEqual(error as? VaultError, .writeBlocked)
        }
        XCTAssertFalse(storage.hasExistingVault)
    }
}
