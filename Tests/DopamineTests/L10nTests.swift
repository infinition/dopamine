import XCTest
@testable import Dopamine

final class L10nTests: XCTestCase {
    private func loadLocale(_ code: String) throws -> [String: String] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("locales/\(code).json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    func testLocaleParity() throws {
        let english = try loadLocale("en")
        let french = try loadLocale("fr")

        XCTAssertFalse(english.isEmpty)
        XCTAssertEqual(Set(english.keys), Set(french.keys), "EN and FR locale keys must match")

        for (key, value) in english {
            XCTAssertFalse(value.isEmpty, "Empty EN value for \(key)")
            XCTAssertFalse(value.contains("\u{2014}"), "Em dash in EN value for \(key)")
            let frenchValue = french[key] ?? ""
            XCTAssertFalse(frenchValue.isEmpty, "Empty FR value for \(key)")
            XCTAssertFalse(frenchValue.contains("\u{2014}"), "Em dash in FR value for \(key)")
            XCTAssertEqual(
                formatSpecifierCount(value),
                formatSpecifierCount(frenchValue),
                "Format specifier mismatch for \(key)"
            )
        }
    }

    func testFormattingAndPlurals() {
        L10n.shared.setLanguage(.english)
        XCTAssertEqual(tr("edge.right"), "Right")
        XCTAssertEqual(trPlural("note.task_count", count: 1), "1 task")
        XCTAssertEqual(trPlural("note.task_count", count: 3), "3 tasks")
        XCTAssertEqual(
            tr("note.dictation_help", tr("shortcut.dictation")),
            "Local dictation (Ctrl + Option + Space)"
        )

        L10n.shared.setLanguage(.french)
        XCTAssertEqual(tr("edge.right"), "Droite")
        XCTAssertEqual(trPlural("note.task_count", count: 0), "0 tâche")
        XCTAssertEqual(trPlural("note.task_count", count: 2), "2 tâches")
        XCTAssertEqual(
            tr("note.dictation_help", tr("shortcut.dictation")),
            "Dictée locale (Ctrl + Option + Espace)"
        )

        L10n.shared.setLanguage(.system)
    }

    private func formatSpecifierCount(_ string: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"%(?:@|ld|d|f|\.\d+f)"#) else { return 0 }
        let range = NSRange(location: 0, length: (string as NSString).length)
        return regex.numberOfMatches(in: string, range: range)
    }
}
