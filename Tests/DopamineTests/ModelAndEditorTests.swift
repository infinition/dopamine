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

    func testAppleNotesListParsingHandlesTabsAndDeletedFolders() {
        let sep = AppleNotesSync.fieldSeparator
        let rec = AppleNotesSync.recordSeparator
        let raw = "id-1\(sep)Title\tWith\tTabs\(sep)Work\(rec)id-2\(sep)Old\(sep)Recently Deleted\(rec)id-3\(sep)Inbox\(sep)Notes\(rec)"
        let parsed = AppleNotesSync.parseNoteList(raw)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].id, "id-1")
        XCTAssertEqual(parsed[0].title, "Title\tWith\tTabs")
        XCTAssertEqual(parsed[0].folder, "Work")
        XCTAssertEqual(parsed[1].id, "id-3")
        XCTAssertEqual(parsed[1].title, "Inbox")
    }

    func testCaretBoldToggleOffAtEmptySelection() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        let regular = NSFont.systemFont(ofSize: 13.5)
        textView.textStorage?.setAttributedString(NSAttributedString(string: "Hello", attributes: [.font: regular]))
        textView.typingAttributes[.font] = regular
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        textView.toggleFontTrait(.boldFontMask)
        let afterFirst = textView.typingAttributes[.font] as? NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: afterFirst!).contains(.boldFontMask))

        textView.toggleFontTrait(.boldFontMask)
        let afterSecond = textView.typingAttributes[.font] as? NSFont
        XCTAssertFalse(NSFontManager.shared.traits(of: afterSecond!).contains(.boldFontMask))
    }

    func testApplyFontSizeChangeScalesExistingRTF() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.isRichText = true
        let manager = NSFontManager.shared
        let bold = manager.convert(NSFont.systemFont(ofSize: 14), toHaveTrait: .boldFontMask)
        textView.textStorage?.setAttributedString(NSAttributedString(string: "Bold text", attributes: [.font: bold]))

        RichTextEditor.applyFontSizeChange(from: 14, to: 17.5, on: textView)

        let updated = textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertEqual(updated?.pointSize ?? 0, 17.5, accuracy: 0.01)
        XCTAssertTrue(manager.traits(of: updated!).contains(.boldFontMask))
    }

    func testMarkdownListShortcuts() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))

        textView.string = "-"
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        XCTAssertTrue(textView.handleMarkdownListShortcut())
        XCTAssertEqual(textView.string, RichListSupport.bulletMarker)

        textView.string = "1."
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertTrue(textView.handleMarkdownListShortcut())
        XCTAssertEqual(textView.string, "1.\t")

        textView.string = "[]"
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertTrue(textView.handleMarkdownListShortcut())
        XCTAssertEqual(textView.string, RichListSupport.uncheckedMarker)

        textView.string = "[x]"
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertTrue(textView.handleMarkdownListShortcut())
        XCTAssertEqual(textView.string, RichListSupport.checkedMarker)
    }

    func testNumberedListAutoRenumbersOnInsertAndRemove() {
        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        textView.string = "First\nSecond\nThird"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "1.\tFirst\n2.\tSecond\n3.\tThird")

        // Place caret at end of "1.\tFirst" and press Return
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        if let retEvent = NSEvent.keyEvent(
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
        ) {
            textView.keyDown(with: retEvent)
        }
        XCTAssertEqual(textView.string, "1.\tFirst\n2.\t\n3.\tSecond\n4.\tThird")

        // Press Return again on the empty item 2 to remove it and renumber following items
        if let retEvent = NSEvent.keyEvent(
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
        ) {
            textView.keyDown(with: retEvent)
        }
        XCTAssertEqual(textView.string, "1.\tFirst\n\n1.\tSecond\n2.\tThird")
    }

    func testDictationAppendPreservesRTFFormatting() throws {
        let manager = NSFontManager.shared
        let bold = manager.convert(NSFont.systemFont(ofSize: 13.5), toHaveTrait: .boldFontMask)
        let original = NSAttributedString(string: "Important", attributes: [.font: bold])
        let rtf = try XCTUnwrap(original.rtf(from: NSRange(location: 0, length: original.length), documentAttributes: [:]))

        let updatedRTF = try XCTUnwrap(DopamineStore.appendPlainText("Dictated note", toRTF: rtf, fontSize: 13.5))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: updatedRTF, documentAttributes: nil))
        XCTAssertEqual(decoded.string, "Important\nDictated note")
        let firstFont = decoded.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertTrue(manager.traits(of: firstFont!).contains(.boldFontMask))
    }

    func testMultiMonitorSharedInnerEdgeDetection() {
        let leftMonitor = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let rightMonitor = NSRect(x: 1920, y: 0, width: 2560, height: 1440)
        let screens = [leftMonitor, rightMonitor]

        XCTAssertTrue(EdgePanelController.isSharedInnerEdge(of: leftMonitor, edge: .right, allFrames: screens))
        XCTAssertFalse(EdgePanelController.isSharedInnerEdge(of: leftMonitor, edge: .left, allFrames: screens))
        XCTAssertTrue(EdgePanelController.isSharedInnerEdge(of: rightMonitor, edge: .left, allFrames: screens))
        XCTAssertFalse(EdgePanelController.isSharedInnerEdge(of: rightMonitor, edge: .right, allFrames: screens))
        XCTAssertFalse(EdgePanelController.isSharedInnerEdge(of: leftMonitor, edge: .right, allFrames: [leftMonitor]))
    }

    func testSettingsDecodeShortcutsDrawerSizeAndMonitorMode() throws {
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacy.drawerSize, .medium)
        XCTAssertEqual(legacy.multiMonitorMode, .outerEdges)
        XCTAssertEqual(legacy.shortcuts, .default)
        XCTAssertTrue(legacy.shortcuts.toggleDrawer.isOptionLetterOnly)
        XCTAssertFalse(legacy.shortcuts.dictation.isOptionLetterOnly)

        let customJSON = """
        {"drawerSize":"large","multiMonitorMode":"primaryOnly","shortcuts":{"toggleDrawer":{"key":"d","keyCode":2,"carbonModifiers":4352}}}
        """
        let custom = try JSONDecoder().decode(AppSettings.self, from: Data(customJSON.utf8))
        XCTAssertEqual(custom.drawerSize, .large)
        XCTAssertEqual(custom.multiMonitorMode, .primaryOnly)
        XCTAssertEqual(custom.shortcuts.toggleDrawer.key, "d")
        XCTAssertEqual(custom.shortcuts.dictation, ShortcutSettings.default.dictation)
    }

    func testNoteExporterMarkdownAndEncryptedBackupRoundTrip() throws {
        let note = StickyNote(
            title: "Project / Plan",
            body: "Ship release",
            tasks: [
                TaskItem(title: "Write tests", isCompleted: true, priority: .high),
                TaskItem(title: "Publish", isCompleted: false)
            ]
        )
        let md = NoteExporter.markdown(for: note)
        XCTAssertTrue(md.contains("# Project / Plan"))
        XCTAssertTrue(md.contains("- [x] Write tests"))
        XCTAssertTrue(md.contains("- [ ] Publish"))
        XCTAssertTrue(md.contains("Ship release"))
        XCTAssertEqual(NoteExporter.sanitizedFilename(for: "Project / Plan"), "Project - Plan")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DopamineExport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let exportedCount = try NoteExporter.exportNotesToFolder([note, note], at: dir)
        XCTAssertEqual(exportedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Project - Plan.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Project - Plan-2.md").path))

        let payload = VaultPayload(notes: [note], settings: AppSettings())
        let encrypted = try NoteExporter.exportEncryptedBackup(payload: payload, passphrase: "secret-passphrase")
        let restored = try NoteExporter.importEncryptedBackup(data: encrypted, passphrase: "secret-passphrase")
        XCTAssertEqual(restored.notes.count, 1)
        XCTAssertEqual(restored.notes.first?.title, "Project / Plan")

        XCTAssertThrowsError(try NoteExporter.importEncryptedBackup(data: encrypted, passphrase: "wrong-passphrase")) { error in
            XCTAssertEqual(error as? NoteExportError, .decryptionFailed)
        }
    }

    func testAppleNotesNormalizedSyncPreventsHTMLWhitespaceFalseConflict() {
        let localBody = "\u{2022}\tFirst item\n\u{2022}\tSecond   item  \r\n1.\tNumbered"
        let htmlConvertedBody = "\u{2022} First item\n\u{2022} Second\u{00A0} item\n1. Numbered"
        XCTAssertEqual(
            AppleNotesSync.normalizedForSync(localBody),
            AppleNotesSync.normalizedForSync(htmlConvertedBody)
        )
        XCTAssertEqual(DopamineStore.hash(localBody), DopamineStore.hash(htmlConvertedBody))

        var note = StickyNote(title: "Checklist", body: localBody + "\nNew line")
        note.appleNoteID = "x-coredata://note/1"
        note.lastSyncedBodyHash = DopamineStore.hash(localBody)
        note.lastSyncedTitleHash = DopamineStore.hash("Checklist")

        // Remote has HTML-normalized version of base text while user added "New line" locally -> must push, NOT conflict.
        let decision = DopamineStore.evaluateRemoteNoteSync(
            note: note,
            remoteTitle: "Checklist",
            remoteBody: htmlConvertedBody,
            remoteStamp: "2026-12-16-40000"
        )
        XCTAssertEqual(decision, .pushLocal)
    }

    func testEvaluateRemoteNoteSyncRespectsStampAndRealConflicts() {
        var note = StickyNote(title: "Plan", body: "Local edit")
        note.appleNoteID = "x-coredata://note/2"
        note.lastSyncedBodyHash = DopamineStore.hash("Original")
        note.lastSyncedRemoteStamp = "2026-12-16-40500"
        note.lastSyncedTitleHash = DopamineStore.hash("Plan")

        // Same remote modification stamp means Apple Notes was not modified since last push.
        let unchangedStampDecision = DopamineStore.evaluateRemoteNoteSync(
            note: note,
            remoteTitle: "Plan",
            remoteBody: "Slightly altered HTML representation",
            remoteStamp: "2026-12-16-40500"
        )
        XCTAssertEqual(unchangedStampDecision, .pushLocal)

        // Different stamp + divergent remote and local edits -> genuine conflict.
        let realConflict = DopamineStore.evaluateRemoteNoteSync(
            note: note,
            remoteTitle: "Plan",
            remoteBody: "Edited on iPhone",
            remoteStamp: "2026-12-16-40999"
        )
        XCTAssertEqual(realConflict, .conflict(remoteBody: "Edited on iPhone"))

        // Clean local + updated remote -> accept remote without conflict.
        note.body = "Original"
        let cleanPull = DopamineStore.evaluateRemoteNoteSync(
            note: note,
            remoteTitle: "Renamed on iPhone",
            remoteBody: "Edited on iPhone",
            remoteStamp: "2026-12-16-40999"
        )
        XCTAssertEqual(cleanPull, .acceptRemote(title: "Renamed on iPhone", body: "Edited on iPhone"))
    }

    func testParsePushOutputExtractsStampAndCanonicalBody() {
        let sep = AppleNotesSync.fieldSeparator
        let raw = "x-coredata://123\(sep)2026-12-16-41200\(sep)My Note\nFirst line\nSecond line\n"
        let parsed = AppleNotesSync.parsePushOutput(raw, fallbackTitle: "My Note")
        XCTAssertEqual(parsed?.id, "x-coredata://123")
        XCTAssertEqual(parsed?.modificationStamp, "2026-12-16-41200")
        XCTAssertEqual(parsed?.canonicalTitle, "My Note")
        XCTAssertEqual(parsed?.canonicalBody, "First line\nSecond line")
    }

    func testNoteViewportRestoresScrollOffsetAndCursorSelection() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 220),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let scrollView = ViewportScrollView(frame: NSRect(x: 0, y: 0, width: 340, height: 220))
        scrollView.hasVerticalScroller = true

        let textView = RichTextView(frame: NSRect(x: 0, y: 0, width: 340, height: 220))
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 340, height: CGFloat.greatestFiniteMagnitude)

        let longBody = (1...80).map { "Line \($0): pinned sticky note content" }.joined(separator: "\n")
        textView.string = longBody
        scrollView.documentView = textView
        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()

        let saved = NoteViewportState(scrollY: 210, selectionLocation: 145, selectionLength: 6)
        RichTextEditor.applyViewportState(
            saved,
            to: scrollView,
            textView: textView,
            restoreSelection: true,
            focusIfMeaningful: false
        )

        XCTAssertEqual(textView.selectedRange(), NSRange(location: 145, length: 6))
        XCTAssertEqual(scrollView.contentView.bounds.origin.y, 210, accuracy: 0.5)

        // Verify Codable persistence on StickyNote
        var note = StickyNote(title: "Pinned", body: longBody, isPinned: true)
        note.savedViewport = saved
        let encoded = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(StickyNote.self, from: encoded)
        XCTAssertEqual(decoded.savedViewport, saved)
    }

    func testRichTextEditorUsesTextKit1AndIgnoresStaleLocalCommitEchoes() {
        let noteID = UUID()
        var committed: [(UUID, String, Data?)] = []
        var firstCommitExpectation: XCTestExpectation? = expectation(description: "first commit")
        var secondCommitExpectation: XCTestExpectation?
        let editor = RichTextEditor(
            plainText: "Line 1\nLine 2",
            rtfData: nil,
            fontSize: 13.5,
            noteID: noteID,
            controller: nil,
            onCommit: { id, text, rtf in
                committed.append((id, text, rtf))
                if committed.count == 1 {
                    firstCommitExpectation?.fulfill()
                    firstCommitExpectation = nil
                } else if committed.count == 2 {
                    secondCommitExpectation?.fulfill()
                    secondCommitExpectation = nil
                }
            }
        )
        let coordinator = editor.makeCoordinator()
        coordinator.noteID = noteID

        let textView = RichTextView(usingTextLayoutManager: false)
        XCTAssertNil(textView.textLayoutManager)
        XCTAssertNotNil(textView.layoutManager)
        textView.delegate = coordinator
        textView.string = "Line 1\nLine 2"
        textView.setSelectedRange(NSRange(location: 6, length: 0))

        // First local edit: press Return after "Line 1"
        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "Line 1\n\nLine 2")
        wait(for: [firstCommitExpectation!], timeout: 1.0)
        XCTAssertEqual(committed.count, 1)
        let firstCommit = committed[0]

        // User immediately types on the new line before SwiftUI finishes applying firstCommit
        secondCommitExpectation = expectation(description: "second commit")
        textView.insertText("Middle", replacementRange: textView.selectedRange())
        XCTAssertEqual(textView.string, "Line 1\nMiddle\nLine 2")
        let caretAfterTyping = textView.selectedRange()

        // Stale echo of firstCommit arrives in updateNSView: must NOT overwrite textView or move caret
        var staleEditor = editor
        staleEditor.plainText = firstCommit.1
        staleEditor.rtfData = firstCommit.2
        staleEditor.syncExternalContentIfNeeded(into: textView, coordinator: coordinator)
        XCTAssertEqual(textView.string, "Line 1\nMiddle\nLine 2")
        XCTAssertEqual(textView.selectedRange(), caretAfterTyping)

        // Second commit flushes and echoes back cleanly
        wait(for: [secondCommitExpectation!], timeout: 1.0)
        XCTAssertEqual(committed.count, 2)
        let secondCommit = committed[1]
        var secondEditor = editor
        secondEditor.plainText = secondCommit.1
        secondEditor.rtfData = secondCommit.2
        secondEditor.syncExternalContentIfNeeded(into: textView, coordinator: coordinator)
        XCTAssertEqual(textView.string, "Line 1\nMiddle\nLine 2")
        XCTAssertEqual(textView.selectedRange(), caretAfterTyping)

        // Genuine external update (e.g. Apple Notes pull or dictation) still updates textView
        var externalEditor = editor
        externalEditor.plainText = "Remote updated content"
        externalEditor.rtfData = nil
        externalEditor.syncExternalContentIfNeeded(into: textView, coordinator: coordinator)
        XCTAssertEqual(textView.string, "Remote updated content")
    }

    func testNumberedListReturnNotifiesOnceAndListExitResetsIndent() {
        final class ChangeCounter: NSObject, NSTextViewDelegate {
            var changeCount = 0
            func textDidChange(_ notification: Notification) {
                changeCount += 1
            }
        }

        let textView = RichTextView(usingTextLayoutManager: false)
        textView.frame = NSRect(x: 0, y: 0, width: 240, height: 120)
        let counter = ChangeCounter()
        textView.delegate = counter

        textView.string = "First\nSecond"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        textView.toggleList(.numbered)
        XCTAssertEqual(textView.string, "1.\tFirst\n2.\tSecond")

        counter.changeCount = 0
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        if let retEvent = NSEvent.keyEvent(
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
        ) {
            textView.keyDown(with: retEvent)
        }
        XCTAssertEqual(textView.string, "1.\tFirst\n2.\t\n3.\tSecond")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 12, length: 0))
        XCTAssertEqual(counter.changeCount, 1)

        // Exiting a list at the end of the note must reset typing paragraph indent to 0
        textView.string = ""
        textView.toggleList(.bullet)
        textView.insertText("Item", replacementRange: textView.selectedRange())
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        func pressReturn() {
            guard let retEvent = NSEvent.keyEvent(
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
            textView.keyDown(with: retEvent)
        }
        pressReturn()
        pressReturn()
        XCTAssertEqual(textView.string, "\u{2022}\tItem\n")
        let typingStyle = textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle
        XCTAssertEqual(typingStyle?.headIndent ?? 0, 0)
        XCTAssertEqual(typingStyle?.firstLineHeadIndent ?? 0, 0)
    }

    func testPasteSanitizesDarkTextAndBackgroundWhilePreservingTraits() throws {
        let manager = NSFontManager.shared
        let boldLarge = manager.convert(NSFont.systemFont(ofSize: 22), toHaveTrait: .boldFontMask)
        let rich = NSAttributedString(
            string: "Pasted bold",
            attributes: [
                .font: boldLarge,
                .foregroundColor: NSColor.black,
                .backgroundColor: NSColor.white,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        )
        let rtfData = try XCTUnwrap(rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
        let decodedFromRTF = try XCTUnwrap(NSAttributedString(rtf: rtfData, documentAttributes: nil))
        let sanitized = RichListSupport.sanitizePastedAttributedString(decodedFromRTF, baseFontSize: 13.5)

        let textView = RichTextView(usingTextLayoutManager: false)
        textView.font = NSFont.systemFont(ofSize: 13.5)
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: 13.5),
            .foregroundColor: RichListSupport.defaultTextColor
        ]
        textView.textStorage?.setAttributedString(
            NSAttributedString(
                string: "Existing ",
                attributes: [.font: NSFont.systemFont(ofSize: 13.5), .foregroundColor: RichListSupport.defaultTextColor]
            )
        )
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(textView.insertSanitizedAttributedString(sanitized, baseFontSize: 13.5))
        XCTAssertEqual(textView.string, "Existing Pasted bold")

        let storage = try XCTUnwrap(textView.textStorage)
        let pastedColor = storage.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor
        XCTAssertTrue(RichListSupport.isReadableOnDarkSurface(pastedColor))
        XCTAssertNil(storage.attribute(.backgroundColor, at: 10, effectiveRange: nil))

        let pastedFont = try XCTUnwrap(storage.attribute(.font, at: 10, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(pastedFont.pointSize, 13.5, accuracy: 0.01)
        XCTAssertTrue(manager.traits(of: pastedFont).contains(.boldFontMask))
        let underline = storage.attribute(.underlineStyle, at: 10, effectiveRange: nil) as? Int
        XCTAssertEqual(underline, NSUnderlineStyle.single.rawValue)

        // Existing saved RTF with black text is healed on load, while already-white text reports no change.
        let healed = RichListSupport.normalizeColorsForDarkEditor(rich)
        XCTAssertTrue(healed.changed)
        let healedColor = healed.attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertTrue(RichListSupport.isReadableOnDarkSurface(healedColor))
        XCTAssertNil(healed.attributed.attribute(.backgroundColor, at: 0, effectiveRange: nil))

        let secondPass = RichListSupport.normalizeColorsForDarkEditor(healed.attributed)
        XCTAssertFalse(secondPass.changed)
    }
}
