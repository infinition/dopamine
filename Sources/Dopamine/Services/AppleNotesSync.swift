import Foundation
import CryptoKit
import AppKit


struct AppleNoteSummary: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let folder: String
}

actor AppleNotesSync {
    enum NoteTextStatus: Sendable {
        case found(title: String, body: String)
        case notFound
        case failed
    }

    static let rootFolderName = "Notes"
    static let rootAccountName = "iCloud"
    static let fieldSeparator = "\u{1F}"
    static let recordSeparator = "\u{1E}"

    static func isDeletedFolderName(_ name: String) -> Bool {
        let normalized = name
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
        if normalized.contains("recently deleted") || normalized.contains("corbeille") || normalized.contains("trash") {
            return true
        }
        return normalized.contains("recemment") && normalized.contains("supprim")
    }

    static func sha256(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func splitTitleAndBody(title: String, plainText: String) -> (title: String, body: String) {
        let trimmedText = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmedText.components(separatedBy: "\n")
        if !cleanTitle.isEmpty {
            guard let first = lines.first else { return (cleanTitle, "") }
            if first.trimmingCharacters(in: .whitespaces) == cleanTitle {
                let body = lines.dropFirst().joined(separator: "\n")
                return (cleanTitle, body.trimmingCharacters(in: .newlines))
            }
            return (cleanTitle, trimmedText)
        }
        guard let first = lines.first else { return ("", "") }
        let fallbackTitle = first.trimmingCharacters(in: .whitespaces)
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines)
        return (fallbackTitle, body)
    }

    static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    func isNotesAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Notes"
        }
    }

    func pushNote(title: String, body: String, existingID: String?) async -> String? {
        let script = """
        on run argv
            set noteTitle to item 1 of argv
            set noteBody to item 2 of argv
            set targetID to item 3 of argv
            set htmlBody to "<h1>" & noteTitle & "</h1><br>" & noteBody

            tell application "Notes"
                if targetID is not "" then
                    set existingNote to note id targetID
                    set body of existingNote to htmlBody
                    return id of existingNote
                end if

                set targetFolder to missing value
                try
                    set targetFolder to folder "\(Self.rootFolderName)" of account "\(Self.rootAccountName)"
                end try
                if targetFolder is missing value then
                    try
                        set targetFolder to default folder of default account
                    end try
                end if
                if targetFolder is missing value then
                    try
                        set targetFolder to first folder of first account
                    end try
                end if
                if targetFolder is missing value then
                    error "Notes folder not found"
                end if

                set createdNote to make new note at targetFolder with properties {body:htmlBody}
                return id of createdNote
            end tell
        end run
        """
        let htmlTitle = Self.escapeHTML(title)
        let htmlBody = Self.escapeHTML(body).replacingOccurrences(of: "\n", with: "<br>")

        let output = await runOSAScript(script, args: [htmlTitle, htmlBody, existingID ?? ""])
        guard let trimmed = output?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    func fetchPlainText(noteID: String) async -> String? {
        if case .found(_, let body) = await fetchPlainTextStatus(noteID: noteID) {
            return body
        }
        return nil
    }

    func fetchPlainTextStatus(noteID: String) async -> NoteTextStatus {
        let script = """
        on run argv
            set targetID to item 1 of argv
            tell application "Notes"
                try
                    set n to note id targetID
                on error
                    return "MISSING"
                end try
                set noteFolder to ""
                try
                    set folderRef to container of n
                    set noteFolder to name of folderRef
                end try
                return "FOUND" & linefeed & noteFolder & linefeed & (plaintext of n)
            end tell
        end run
        """
        guard let raw = await runOSAScript(script, args: [noteID]) else { return .failed }
        if raw.trimmingCharacters(in: .whitespacesAndNewlines) == "MISSING" {
            return .notFound
        }
        guard let envelope = Self.parseNoteEnvelope(raw) else { return .failed }
        if Self.isDeletedFolderName(envelope.folder) {
            return .notFound
        }
        let split = Self.splitTitleAndBody(title: "", plainText: envelope.text)
        return .found(title: split.title, body: split.body.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func parseNoteEnvelope(_ raw: String) -> (folder: String, text: String)? {
        let prefix = "FOUND\n"
        guard raw.hasPrefix(prefix) else { return nil }
        let rest = String(raw.dropFirst(prefix.count))
        guard let newline = rest.firstIndex(of: "\n") else {
            return (rest, "")
        }
        let folder = String(rest[..<newline])
        let text = String(rest[rest.index(after: newline)...])
        return (folder, text)
    }

    func listNotes(limit: Int = 1000) async -> [AppleNoteSummary]? {
        let script = """
        on run argv
            set limitCount to (item 1 of argv) as integer
            set fieldSep to character id 31
            set recordSep to character id 30
            tell application "Notes"
                set total to count of notes
                if total > limitCount then set total to limitCount
                set output to ""
                repeat with i from 1 to total
                    set n to note i
                    set noteID to id of n
                    set noteTitle to name of n
                    set noteFolder to ""
                    try
                        set folderRef to container of n
                        set noteFolder to name of folderRef
                    end try
                    if noteTitle is missing value then set noteTitle to ""
                    if noteFolder is missing value then set noteFolder to ""
                    set output to output & noteID & fieldSep & noteTitle & fieldSep & noteFolder & recordSep
                end repeat
                return output
            end tell
        end run
        """
        guard let raw = await runOSAScript(script, args: [String(limit)]) else { return nil }
        return Self.parseNoteList(raw)
    }

    static func parseNoteList(_ raw: String) -> [AppleNoteSummary] {
        var result: [AppleNoteSummary] = []
        let records = raw.components(separatedBy: recordSeparator)
        for record in records where !record.isEmpty {
            let trimmedRecord = record.trimmingCharacters(in: .newlines)
            guard !trimmedRecord.isEmpty else { continue }
            let parts = trimmedRecord.components(separatedBy: fieldSeparator)
            guard let id = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { continue }
            let title = parts.count > 1 ? parts[1].replacingOccurrences(of: "\n", with: " ") : ""
            let folder = parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !Self.isDeletedFolderName(folder) else { continue }
            result.append(AppleNoteSummary(id: id, title: title, folder: folder))
        }
        return result
    }

    func fetchAnyNoteText(noteID: String) async -> String? {
        let script = """
        on run argv
            set targetID to item 1 of argv
            tell application "Notes"
                try
                    set n to note id targetID
                on error
                    return "MISSING"
                end try
                set noteFolder to ""
                try
                    set folderRef to container of n
                    set noteFolder to name of folderRef
                end try
                return "FOUND" & linefeed & noteFolder & linefeed & (plaintext of n)
            end tell
        end run
        """
        guard let raw = await runOSAScript(script, args: [noteID]),
              let envelope = Self.parseNoteEnvelope(raw),
              !Self.isDeletedFolderName(envelope.folder) else { return nil }
        return envelope.text
    }

    /// Executes osascript asynchronously without blocking Swift's cooperative pool
    /// and drains stdout before waiting for process exit to avoid pipe buffer deadlocks.
    private func runOSAScript(_ source: String, args: [String]) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source, "--"] + args

                let outPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()
                    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    guard process.terminationStatus == 0 else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: String(data: data, encoding: .utf8))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
