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
        case found(String)
        case notFound
        case failed
    }

    static let rootFolderName = "Notes"
    static let rootAccountName = "iCloud"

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
                    error "iCloud Notes root folder not found"
                end if

                set createdNote to make new note at targetFolder with properties {body:htmlBody}
                return id of createdNote
            end tell
        end run
        """
        let htmlTitle = Self.escapeHTML(title)
        let htmlBody = Self.escapeHTML(body).replacingOccurrences(of: "\n", with: "<br>")

        let output = runOSAScript(script, args: [htmlTitle, htmlBody, existingID ?? ""])
        return output?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchPlainText(noteID: String) async -> String? {
        if case .found(let text) = await fetchPlainTextStatus(noteID: noteID) {
            return text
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
        guard let raw = runOSAScript(script, args: [noteID]) else { return .failed }
        if raw.trimmingCharacters(in: .whitespacesAndNewlines) == "MISSING" {
            return .notFound
        }
        guard let envelope = Self.parseNoteEnvelope(raw) else { return .failed }
        if Self.isDeletedFolderName(envelope.folder) {
            return .notFound
        }
        let lines = envelope.text.components(separatedBy: .newlines)
        guard lines.count > 1 else { return .found("") }
        return .found(lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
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
                    set output to output & noteID & tab & noteTitle & tab & noteFolder & linefeed
                end repeat
                return output
            end tell
        end run
        """
        guard let raw = runOSAScript(script, args: [String(limit)]) else { return nil }
        var result: [AppleNoteSummary] = []
        for line in raw.components(separatedBy: .newlines) where !line.isEmpty {
            let parts = line.components(separatedBy: "\t")
            guard let id = parts.first, !id.isEmpty else { continue }
            let title = parts.count > 1 ? parts[1] : ""
            let folder = parts.count > 2 ? parts[2] : ""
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
        guard let raw = runOSAScript(script, args: [noteID]),
              let envelope = Self.parseNoteEnvelope(raw),
              !Self.isDeletedFolderName(envelope.folder) else { return nil }
        return envelope.text
    }

    private func runOSAScript(_ source: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source, "--"] + args

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
