import Foundation
import CryptoKit
import CommonCrypto

enum NoteExportError: Error, Equatable {
    case emptyPassphrase
    case invalidFormat
    case decryptionFailed
    case keyDerivationFailed
}

enum NoteExporter {
    private static let backupMagic = Data("DOPA1".utf8)
    private static let saltLength = 16
    private static let pbkdf2Rounds: UInt32 = 150_000

    static func markdown(for note: StickyNote) -> String {
        var lines: [String] = []
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("# \(title.isEmpty ? tr("note.untitled") : title)")
        lines.append("")

        if !note.tasks.isEmpty {
            for task in note.tasks {
                let box = task.isCompleted ? "[x]" : "[ ]"
                var extras: [String] = []
                if let due = task.dueDate {
                    extras.append(trDate(due))
                }
                if task.priority != .none {
                    extras.append(task.priority.label)
                }
                let suffix = extras.isEmpty ? "" : " (\(extras.joined(separator: ", ")))"
                lines.append("- \(box) \(task.title)\(suffix)")
            }
            lines.append("")
        }

        let trimmedBody = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            lines.append(trimmedBody)
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    static func sanitizedFilename(for title: String) -> String {
        let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = base
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "note" : String(cleaned.prefix(80))
    }

    static func exportNotesToFolder(_ notes: [StickyNote], at directoryURL: URL) throws -> Int {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        var usedNames: Set<String> = []
        var count = 0

        for note in notes {
            let stem = sanitizedFilename(for: note.title)
            var candidate = stem
            var suffix = 2
            while usedNames.contains(candidate.lowercased()) {
                candidate = "\(stem)-\(suffix)"
                suffix += 1
            }
            usedNames.insert(candidate.lowercased())
            let fileURL = directoryURL.appendingPathComponent("\(candidate).md")
            let content = markdown(for: note)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            count += 1
        }
        return count
    }

    static func exportEncryptedBackup(payload: VaultPayload, passphrase: String) throws -> Data {
        guard !passphrase.isEmpty else { throw NoteExportError.emptyPassphrase }
        let encoded = try JSONEncoder().encode(payload)
        let salt = randomSalt()
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let sealed = try AES.GCM.seal(encoded, using: key)
        guard let combined = sealed.combined else {
            throw NoteExportError.invalidFormat
        }
        var output = Data()
        output.append(backupMagic)
        output.append(salt)
        output.append(combined)
        return output
    }

    static func importEncryptedBackup(data: Data, passphrase: String) throws -> VaultPayload {
        guard !passphrase.isEmpty else { throw NoteExportError.emptyPassphrase }
        let headerLength = backupMagic.count + saltLength
        guard data.count > headerLength,
              data.prefix(backupMagic.count) == backupMagic else {
            throw NoteExportError.invalidFormat
        }
        let salt = data.subdata(in: backupMagic.count..<headerLength)
        let ciphertext = data.subdata(in: headerLength..<data.count)
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: ciphertext)
        } catch {
            throw NoteExportError.invalidFormat
        }
        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(box, using: key)
        } catch {
            throw NoteExportError.decryptionFailed
        }
        return try JSONDecoder().decode(VaultPayload.self, from: plaintext)
    }

    private static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: saltLength)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    private static func deriveKey(passphrase: String, salt: Data) throws -> SymmetricKey {
        let passwordData = Data(passphrase.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status: Int32 = passwordData.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.baseAddress?.assumingMemoryBound(to: Int8.self),
                    passwordData.count,
                    saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    pbkdf2Rounds,
                    &derived,
                    derived.count
                )
            }
        }
        guard status == kCCSuccess else {
            throw NoteExportError.keyDerivationFailed
        }
        return SymmetricKey(data: derived)
    }
}
