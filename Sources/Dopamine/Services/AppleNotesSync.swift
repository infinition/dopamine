import Foundation
import CryptoKit
import AppKit


struct AppleNoteSummary: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let folder: String
}

actor AppleNotesSync {
    private let folderName = "Dopamine"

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
            set targetFolderName to item 1 of argv
            set noteTitle to item 2 of argv
            set noteBody to item 3 of argv
            set targetID to item 4 of argv

            tell application "Notes"
                if not (exists folder targetFolderName) then
                    make new folder with properties {name:targetFolderName}
                end if
                set targetFolder to folder targetFolderName

                if targetID is not "" then
                    try
                        set existingNote to note id targetID of targetFolder
                        set body of existingNote to "<h1>" & noteTitle & "</h1><br>" & noteBody
                        return id of existingNote
                    end try
                end if

                set createdNote to make new note at targetFolder with properties {body:"<h1>" & noteTitle & "</h1><br>" & noteBody}
                return id of createdNote
            end tell
        end run
        """
        let htmlTitle = Self.escapeHTML(title)
        let htmlBody = Self.escapeHTML(body).replacingOccurrences(of: "\n", with: "<br>")

        let output = runOSAScript(script, args: [folderName, htmlTitle, htmlBody, existingID ?? ""])
        return output?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchPlainText(noteID: String) async -> String? {
        let script = """
        on run argv
            set targetFolderName to item 1 of argv
            set targetID to item 2 of argv
            tell application "Notes"
                if not (exists folder targetFolderName) then return ""
                set targetFolder to folder targetFolderName
                try
                    set n to note id targetID of targetFolder
                    return plaintext of n
                on error
                    return ""
                end try
            end tell
        end run
        """
        guard let raw = runOSAScript(script, args: [folderName, noteID]) else { return nil }
        let lines = raw.components(separatedBy: .newlines)
        guard lines.count > 1 else { return "" }
        return lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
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
                        set noteFolder to name of container of n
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
            result.append(AppleNoteSummary(id: id, title: title, folder: folder))
        }
        return result
    }

    func fetchAnyNoteText(noteID: String) async -> String? {
        let script = """
        on run argv
            set targetID to item 1 of argv
            tell application "Notes"
                repeat with f in folders
                    try
                        return plaintext of (note id targetID of f)
                    end try
                end repeat
                error "Note not found"
            end tell
        end run
        """
        guard let raw = runOSAScript(script, args: [noteID]) else { return nil }
        return raw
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
