import XCTest
import AppKit
@testable import Dopamine

@MainActor
final class ModelAndEditorTests: XCTestCase {
    func testLegacyTaskWithoutPriorityDecodes() throws {
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","title":"Call mom","isCompleted":false}
        """
        let task = try JSONDecoder().decode(TaskItem.self, from: Data(json.utf8))
        XCTAssertEqual(task.title, "Call mom")
        XCTAssertEqual(task.priority, .none)
        XCTAssertFalse(task.isCompleted)
    }

    func testSettingsNormalizeHorizontalEdgeAndDecodeLaunchAtLogin() throws {
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edge\":\"top\"}".utf8))
        XCTAssertEqual(legacy.edge, .right)
        XCTAssertFalse(legacy.launchAtLogin)
        XCTAssertFalse(legacy.appleGlassStyle)
        XCTAssertEqual(legacy.pinnedAutoHideDelay, 60, accuracy: 0.001)

        let glass = try JSONDecoder().decode(AppSettings.self, from: Data("{\"appleGlassStyle\":true}".utf8))
        XCTAssertTrue(glass.appleGlassStyle)

        let side = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edge\":\"left\",\"launchAtLogin\":true,\"edgeRevealDelay\":2.25,\"edgeHideDelay\":1.75}".utf8))
        XCTAssertEqual(side.edge, .left)
        XCTAssertTrue(side.launchAtLogin)
        XCTAssertEqual(side.edgeRevealDelay, 2.25, accuracy: 0.001)
        XCTAssertEqual(side.edgeHideDelay, 1.75, accuracy: 0.001)
        XCTAssertEqual(legacy.edgeHideDelay, 0, accuracy: 0.001)

        let clampedHigh = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edgeRevealDelay\":99}".utf8))
        XCTAssertEqual(clampedHigh.edgeRevealDelay, 5, accuracy: 0.001)
        let clampedLow = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edgeRevealDelay\":-3}".utf8))
        XCTAssertEqual(clampedLow.edgeRevealDelay, 0, accuracy: 0.001)

        let hideHigh = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edgeHideDelay\":99}".utf8))
        XCTAssertEqual(hideHigh.edgeHideDelay, 5, accuracy: 0.001)
        let hideLow = try JSONDecoder().decode(AppSettings.self, from: Data("{\"edgeHideDelay\":-2}".utf8))
        XCTAssertEqual(hideLow.edgeHideDelay, 0, accuracy: 0.001)

        let pinnedDelay = try JSONDecoder().decode(AppSettings.self, from: Data("{\"pinnedAutoHideDelay\":120}".utf8))
        XCTAssertEqual(pinnedDelay.pinnedAutoHideDelay, 120, accuracy: 0.001)
        let pinnedHigh = try JSONDecoder().decode(AppSettings.self, from: Data("{\"pinnedAutoHideDelay\":999}".utf8))
        XCTAssertEqual(pinnedHigh.pinnedAutoHideDelay, 300, accuracy: 0.001)
        let pinnedLow = try JSONDecoder().decode(AppSettings.self, from: Data("{\"pinnedAutoHideDelay\":1}".utf8))
        XCTAssertEqual(pinnedLow.pinnedAutoHideDelay, 5, accuracy: 0.001)
    }

    func testEdgeCloseDelayMapping() {
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: true, configured: 0), 0.35, accuracy: 0.001)
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: true, configured: 0.25), 0.35, accuracy: 0.001)
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: true, configured: 2), 2, accuracy: 0.001)
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: true, configured: 9), 5, accuracy: 0.001)
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: false, configured: 0), 0, accuracy: 0.001)
        XCTAssertEqual(EdgePanelController.closeDelay(drawerOpen: false, configured: 3.5), 3.5, accuracy: 0.001)
    }

    func testPriorityEventKitMapping() {
        XCTAssertEqual(TaskPriority.high.eventKitValue, 1)
        XCTAssertEqual(TaskPriority.medium.eventKitValue, 5)
        XCTAssertEqual(TaskPriority.low.eventKitValue, 9)
        XCTAssertEqual(TaskPriority.none.eventKitValue, 0)
        XCTAssertEqual(TaskPriority(eventKitPriority: 3), .high)
        XCTAssertEqual(TaskPriority(eventKitPriority: 5), .medium)
        XCTAssertEqual(TaskPriority(eventKitPriority: 8), .low)
        XCTAssertEqual(TaskPriority(eventKitPriority: 0), .none)
    }

    func testListAndStrikethroughFormatting() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.string = "First line\nSecond line"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))

        textView.toggleList(.bullet)
        XCTAssertEqual(textView.string, "\u{2022}\tFirst line\n\u{2022}\tSecond line")
        let listStyle = textView.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertTrue(listStyle?.textLists.isEmpty ?? false)
        XCTAssertEqual(listStyle?.headIndent, RichListSupport.textIndent)

        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "1.\tFirst line\n2.\tSecond line")
        let numberedStyle = textView.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertTrue(numberedStyle?.textLists.isEmpty ?? false)
        XCTAssertEqual(numberedStyle?.headIndent, RichListSupport.textIndent)

        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "First line\nSecond line")
        let plainStyle = textView.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertTrue(plainStyle?.textLists.isEmpty ?? true)
        XCTAssertEqual(plainStyle?.headIndent ?? 0, 0)

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        textView.toggleStrikethrough()
        let strike = textView.textStorage?.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) as? Int
        XCTAssertEqual(strike, NSUnderlineStyle.single.rawValue)
    }

    func testToggleFontTraitPreservesMixedFonts() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        let manager = NSFontManager.shared
        let regular = NSFont.systemFont(ofSize: 12)
        let italic = manager.convert(NSFont.systemFont(ofSize: 18), toHaveTrait: .italicFontMask)
        let source = NSMutableAttributedString(string: "First", attributes: [.font: regular])
        source.append(NSAttributedString(string: "Second", attributes: [.font: italic]))
        textView.textStorage?.setAttributedString(source)
        textView.setSelectedRange(NSRange(location: 0, length: source.length))

        textView.toggleFontTrait(.boldFontMask)

        let first = textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let second = textView.textStorage?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont
        XCTAssertEqual(first?.pointSize, 12)
        XCTAssertEqual(second?.pointSize, 18)
        XCTAssertTrue(manager.traits(of: first!).contains(.boldFontMask))
        XCTAssertTrue(manager.traits(of: second!).contains(.boldFontMask))
        XCTAssertTrue(manager.traits(of: second!).contains(.italicFontMask))

        textView.toggleFontTrait(.boldFontMask)

        let unboldFirst = textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let unboldSecond = textView.textStorage?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont
        XCTAssertEqual(unboldFirst?.pointSize, 12)
        XCTAssertEqual(unboldSecond?.pointSize, 18)
        XCTAssertFalse(manager.traits(of: unboldFirst!).contains(.boldFontMask))
        XCTAssertFalse(manager.traits(of: unboldSecond!).contains(.boldFontMask))
        XCTAssertTrue(manager.traits(of: unboldSecond!).contains(.italicFontMask))
    }

    func testListToggleOnSingleParagraphKeepsOthers() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.string = "First line\nSecond line"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.toggleList(.bullet)
        XCTAssertEqual(textView.string, "\u{2022}\tFirst line\nSecond line")
        textView.toggleList(.bullet)
        XCTAssertEqual(textView.string, "First line\nSecond line")
    }

    func testListEmptyNoteInsertsMarker() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "1.\t")
        XCTAssertEqual(textView.selectedRange().location, 3)
        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "")
    }


    func testListReturnContinuesAndExitsList() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.string = ""
        textView.toggleList(.numbered)
        textView.insertText("First", replacementRange: textView.selectedRange())
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))

        func pressReturn() {
            guard let event = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "\r",
                charactersIgnoringModifiers: "\r",
                isARepeat: false,
                keyCode: 36
            ) else { return }
            textView.keyDown(with: event)
        }

        pressReturn()
        XCTAssertEqual(textView.string, "1.\tFirst\n2.\t")
        pressReturn()
        XCTAssertEqual(textView.string, "1.\tFirst\n")
        textView.insertText("Plain", replacementRange: textView.selectedRange())
        XCTAssertEqual(textView.string, "1.\tFirst\nPlain")
    }

    func testChecklistFormattingToggleAndReturn() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.toggleList(.checklist)
        XCTAssertEqual(textView.string, RichListSupport.uncheckedMarker)
        XCTAssertEqual(textView.selectedRange().location, RichListSupport.uncheckedMarker.utf16.count)
        textView.insertText("Task", replacementRange: textView.selectedRange())
        XCTAssertEqual(textView.string, RichListSupport.uncheckedMarker + "Task")

        textView.toggleChecklistMarker(at: 0)
        XCTAssertEqual(textView.string, RichListSupport.checkedMarker + "Task")

        func pressReturn() {
            guard let event = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "\r",
                charactersIgnoringModifiers: "\r",
                isARepeat: false,
                keyCode: 36
            ) else { return }
            textView.keyDown(with: event)
        }

        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        pressReturn()
        XCTAssertEqual(textView.string, RichListSupport.checkedMarker + "Task\n" + RichListSupport.uncheckedMarker)
        pressReturn()
        XCTAssertEqual(textView.string, RichListSupport.checkedMarker + "Task\n")

        textView.string = "First\nSecond"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        textView.toggleList(.checklist)
        XCTAssertEqual(textView.string, RichListSupport.uncheckedMarker + "First\n" + RichListSupport.uncheckedMarker + "Second")
        let checklistStyle = textView.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertTrue(checklistStyle?.textLists.isEmpty ?? false)
        XCTAssertEqual(checklistStyle?.headIndent, RichListSupport.textIndent)

        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        textView.toggleList(.checklist)
        XCTAssertEqual(textView.string, "First\nSecond")
    }

    func testListBackspaceRemovesMarker() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.string = ""
        textView.toggleList(.bullet)
        textView.insertText("Item", replacementRange: textView.selectedRange())
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\u{7f}",
            charactersIgnoringModifiers: "\u{7f}",
            isARepeat: false,
            keyCode: 51
        ) else { return XCTFail("event") }
        textView.keyDown(with: event)
        XCTAssertEqual(textView.string, "Item")
        XCTAssertEqual(textView.selectedRange().location, 0)
    }

    func testLegacyMaterializedListMarkerIsNotDuplicated() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.textLists = [NSTextList(markerFormat: .decimal, options: 0)]
        let source = NSAttributedString(
            string: "\t1\tOne\n\t2\tTwo",
            attributes: [.font: NSFont.systemFont(ofSize: 13), .paragraphStyle: paragraph]
        )
        let migrated = RichListSupport.normalizeLegacyLists(source)
        XCTAssertEqual(migrated.string, "1.\tOne\n2.\tTwo")

        let bullets = NSMutableParagraphStyle()
        bullets.textLists = [NSTextList(markerFormat: .disc, options: 0)]
        let bulletSource = NSAttributedString(
            string: "\t\u{2022}\tFirst\nSecond",
            attributes: [.font: NSFont.systemFont(ofSize: 13), .paragraphStyle: bullets]
        )
        XCTAssertEqual(RichListSupport.normalizeLegacyLists(bulletSource).string, "\u{2022}\tFirst\n\u{2022}\tSecond")
    }

    func testLegacyRTFListMigratesToVisibleMarkers() throws {
        let paragraph = NSMutableParagraphStyle()
        paragraph.textLists = [NSTextList(markerFormat: .decimal, options: 0)]
        paragraph.firstLineHeadIndent = 0
        paragraph.headIndent = 18
        let source = NSAttributedString(
            string: "One\nTwo",
            attributes: [.font: NSFont.systemFont(ofSize: 13), .paragraphStyle: paragraph]
        )
        let writer = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        writer.textStorage?.setAttributedString(source)
        let rtf = try XCTUnwrap(writer.rtf(from: NSRange(location: 0, length: source.length)))
        let loaded = try XCTUnwrap(NSAttributedString(rtf: rtf, documentAttributes: nil))
        let migrated = RichListSupport.normalizeLegacyLists(loaded)
        XCTAssertEqual(migrated.string, "1.\tOne\n2.\tTwo")
        let style = migrated.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertTrue(style?.textLists.isEmpty ?? false)
        XCTAssertEqual(style?.headIndent, RichListSupport.textIndent)
    }


    func testReminderReconciliationRemovesDeletedTasksAndUpdatesLinked() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        var notes = [
            StickyNote(
                title: "Plan",
                tasks: [
                    TaskItem(title: "Keep", ekIdentifier: "linked-1"),
                    TaskItem(title: "Removed in Reminders", ekIdentifier: "linked-2"),
                    TaskItem(title: "Local only")
                ]
            )
        ]
        let states: [String: RemindersSync.RemoteState] = [
            "linked-1": RemindersSync.RemoteState(
                title: "Keep updated",
                completed: true,
                due: due,
                priority: .high
            )
        ]
        let changed = DopamineStore.reconcileLinkedTasks(in: &notes, with: states)
        XCTAssertTrue(changed)
        XCTAssertEqual(notes[0].tasks.map(\.title), ["Keep updated", "Local only"])
        XCTAssertEqual(notes[0].tasks[0].ekIdentifier, "linked-1")
        XCTAssertTrue(notes[0].tasks[0].isCompleted)
        XCTAssertEqual(notes[0].tasks[0].dueDate, due)
        XCTAssertEqual(notes[0].tasks[0].priority, .high)
        XCTAssertNil(notes[0].tasks[1].ekIdentifier)

        let unchanged = DopamineStore.reconcileLinkedTasks(in: &notes, with: states)
        XCTAssertFalse(unchanged)
    }

    func testQuickReminderPresets() {
        let calendar = Calendar.current
        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 14, minute: 30))!
        let tonightSameDay = QuickReminderPopover.tonight(from: afternoon)
        XCTAssertEqual(calendar.component(.day, from: tonightSameDay), 14)
        XCTAssertEqual(calendar.component(.hour, from: tonightSameDay), 18)
        XCTAssertEqual(calendar.component(.minute, from: tonightSameDay), 0)

        let lateEvening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 19, minute: 0))!
        let tonightNextDay = QuickReminderPopover.tonight(from: lateEvening)
        XCTAssertEqual(calendar.component(.day, from: tonightNextDay), 15)
        XCTAssertEqual(calendar.component(.hour, from: tonightNextDay), 18)

        let tomorrow = QuickReminderPopover.tomorrowMorning(from: afternoon)
        XCTAssertEqual(calendar.component(.day, from: tomorrow), 15)
        XCTAssertEqual(calendar.component(.hour, from: tomorrow), 9)
        XCTAssertEqual(calendar.component(.minute, from: tomorrow), 0)
    }

    func testAppleNoteImportSplitsTitle() {
        let withTitle = AppleNotesSync.splitTitleAndBody(title: "Groceries", plainText: "Groceries\nMilk\nEggs\n")
        XCTAssertEqual(withTitle.title, "Groceries")
        XCTAssertEqual(withTitle.body, "Milk\nEggs")

        let withoutTitle = AppleNotesSync.splitTitleAndBody(title: "Ideas", plainText: "First idea\nSecond idea")
        XCTAssertEqual(withoutTitle.title, "Ideas")
        XCTAssertEqual(withoutTitle.body, "First idea\nSecond idea")

        let missingTitle = AppleNotesSync.splitTitleAndBody(title: "", plainText: "Heading\nDetails")
        XCTAssertEqual(missingTitle.title, "Heading")
        XCTAssertEqual(missingTitle.body, "Details")
    }

    func testAppleNotesDeletedFolderDetection() {
        XCTAssertTrue(AppleNotesSync.isDeletedFolderName("Recently Deleted"))
        XCTAssertTrue(AppleNotesSync.isDeletedFolderName("Récemment supprimé"))
        XCTAssertTrue(AppleNotesSync.isDeletedFolderName("Récemment supprimées"))
        XCTAssertTrue(AppleNotesSync.isDeletedFolderName("Corbeille"))
        XCTAssertFalse(AppleNotesSync.isDeletedFolderName("Notes"))
        XCTAssertFalse(AppleNotesSync.isDeletedFolderName("Dopamine"))
        XCTAssertFalse(AppleNotesSync.isDeletedFolderName("Travail"))

        let envelope = AppleNotesSync.parseNoteEnvelope("FOUND\nNotes\nTitle\nBody\n")
        XCTAssertEqual(envelope?.folder, "Notes")
        XCTAssertEqual(envelope?.text, "Title\nBody\n")
        XCTAssertNil(AppleNotesSync.parseNoteEnvelope("MISSING"))
    }
}
