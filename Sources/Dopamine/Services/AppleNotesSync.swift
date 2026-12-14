import Foundation
import CryptoKit
import AppKit

actor AppleNotesSync {
    private let folderName = "Dopamine"

    static func sha256(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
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
