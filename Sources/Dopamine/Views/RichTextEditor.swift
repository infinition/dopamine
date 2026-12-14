import SwiftUI
import AppKit

enum RichListStyle {
    case bullet
    case numbered

    var markerFormat: NSTextList.MarkerFormat {
        switch self {
        case .bullet: return .disc
        case .numbered: return .decimal
        }
    }
}

/// Contrôleur partagé entre la barre de formatage SwiftUI et le NSTextView natif.
final class RichTextController {
    weak var textView: RichTextView?

    func toggleBold() {
        textView?.toggleFontTrait(.boldFontMask)
        focus()
    }

    func toggleItalic() {
        textView?.toggleFontTrait(.italicFontMask)
        focus()
    }

    func toggleUnderline() {
        textView?.toggleUnderline()
        focus()
    }

    func toggleStrikethrough() {
        textView?.toggleStrikethrough()
        focus()
    }

    func toggleBulletList() {
        textView?.toggleList(.bullet)
        focus()
    }

    func toggleNumberedList() {
        textView?.toggleList(.numbered)
        focus()
    }

    func align(_ alignment: NSTextAlignment) {
        textView?.setAlignment(alignment)
        focus()
    }

    private func focus() {
        if let textView {
            textView.window?.makeFirstResponder(textView)
        }
    }
}

/// NSTextView subclass with native Cmd+B / Cmd+I / Cmd+U handling and clickable links.
final class RichTextView: NSTextView {
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if let key = event.charactersIgnoringModifiers?.lowercased() {
            if modifiers == .command {
                switch key {
                case "b":
                    toggleFontTrait(.boldFontMask)
                    return
                case "i":
                    toggleFontTrait(.italicFontMask)
                    return
                case "u":
                    toggleUnderline()
                    return
                default:
                    break
                }
            } else if modifiers == [.command, .shift], key == "x" {
                toggleStrikethrough()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if let url = link(at: event) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    private func currentFont(at index: Int) -> NSFont {
        let length = textStorage?.length ?? 0
        if length > 0 {
            let safeIndex = min(max(index, 0), length - 1)
            if let existing = textStorage?.attribute(.font, at: safeIndex, effectiveRange: nil) as? NSFont {
                return existing
            }
        }
        if let typingFont = typingAttributes[.font] as? NSFont {
            return typingFont
        }
        return font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
    }

    func toggleFontTrait(_ trait: NSFontTraitMask) {
        let range = selectedRange()
        let manager = NSFontManager.shared
        let baseFont = currentFont(at: range.location)
        let hasTrait = manager.traits(of: baseFont).contains(trait)
        let newFont: NSFont
        if hasTrait {
            newFont = manager.convert(baseFont, toNotHaveTrait: trait)
        } else {
            newFont = manager.convert(baseFont, toHaveTrait: trait)
        }

        if range.length > 0 {
            if shouldChangeText(in: range, replacementString: nil) {
                textStorage?.addAttribute(.font, value: newFont, range: range)
                didChangeText()
            }
        }
        typingAttributes[.font] = newFont
    }

    func toggleUnderline() {
        let range = selectedRange()
        let current = range.length > 0
            ? textStorage?.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int
            : typingAttributes[.underlineStyle] as? Int
        let isUnderlined = (current ?? 0) != 0
        if range.length > 0 {
            if shouldChangeText(in: range, replacementString: nil) {
                if isUnderlined {
                    textStorage?.removeAttribute(.underlineStyle, range: range)
                } else {
                    textStorage?.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                }
                didChangeText()
            }
        }
        if isUnderlined {
            typingAttributes.removeValue(forKey: .underlineStyle)
        } else {
            typingAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
    }

    func toggleStrikethrough() {
        let range = selectedRange()
        let current = range.length > 0
            ? textStorage?.attribute(.strikethroughStyle, at: range.location, effectiveRange: nil) as? Int
            : typingAttributes[.strikethroughStyle] as? Int
        let isStruck = (current ?? 0) != 0
        if range.length > 0 {
            if shouldChangeText(in: range, replacementString: nil) {
                if isStruck {
                    textStorage?.removeAttribute(.strikethroughStyle, range: range)
                } else {
                    textStorage?.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                }
                didChangeText()
            }
        }
        if isStruck {
            typingAttributes.removeValue(forKey: .strikethroughStyle)
        } else {
            typingAttributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
    }

    func toggleList(_ style: RichListStyle) {
        guard let storage = textStorage else { return }
        let marker = style.markerFormat
        let selected = selectedRange()

        if storage.length == 0 {
            let paragraph = NSMutableParagraphStyle()
            paragraph.textLists = [NSTextList(markerFormat: marker, options: 0)]
            paragraph.firstLineHeadIndent = 0
            paragraph.headIndent = 18
            typingAttributes[.paragraphStyle] = paragraph
            return
        }

        guard let targetRange = paragraphRange(for: selected, in: storage) else { return }
        let existing = storage.attribute(.paragraphStyle, at: targetRange.location, effectiveRange: nil) as? NSParagraphStyle
        let alreadyListed = (existing?.textLists ?? []).contains { $0.markerFormat == marker }
        guard shouldChangeText(in: targetRange, replacementString: nil) else { return }

        let sharedList = NSTextList(markerFormat: marker, options: 0)
        storage.beginEditing()
        storage.enumerateAttribute(.paragraphStyle, in: targetRange, options: []) { value, range, _ in
            let paragraph = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            var lists = paragraph.textLists
            if alreadyListed {
                lists.removeAll { $0.markerFormat == marker }
                paragraph.textLists = lists
                if lists.isEmpty {
                    paragraph.firstLineHeadIndent = 0
                    paragraph.headIndent = 0
                }
            } else {
                lists.removeAll { $0.markerFormat == .disc || $0.markerFormat == .decimal }
                lists.append(sharedList)
                paragraph.textLists = lists
                paragraph.firstLineHeadIndent = 0
                paragraph.headIndent = 18
            }
            storage.addAttribute(.paragraphStyle, value: paragraph, range: range)
        }
        storage.endEditing()
        didChangeText()
        syncTypingParagraphStyle(from: storage)
    }

    func setAlignment(_ alignment: NSTextAlignment) {
        guard let storage = textStorage else { return }
        if storage.length == 0 {
            let paragraph = (typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            paragraph.alignment = alignment
            typingAttributes[.paragraphStyle] = paragraph
            return
        }
        let selected = selectedRange()
        guard let targetRange = paragraphRange(for: selected, in: storage) else { return }
        guard shouldChangeText(in: targetRange, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttribute(.paragraphStyle, in: targetRange, options: []) { value, range, _ in
            let paragraph = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            paragraph.alignment = alignment
            storage.addAttribute(.paragraphStyle, value: paragraph, range: range)
        }
        storage.endEditing()
        didChangeText()
        syncTypingParagraphStyle(from: storage)
    }

    private func paragraphRange(for selected: NSRange, in storage: NSTextStorage) -> NSRange? {
        let string = storage.string as NSString
        guard string.length > 0 else { return nil }
        let location = min(max(selected.location, 0), string.length - 1)
        let length = selected.length > 0 ? min(selected.length, string.length - location) : 0
        return string.paragraphRange(for: NSRange(location: location, length: length))
    }

    private func syncTypingParagraphStyle(from storage: NSTextStorage) {
        guard storage.length > 0 else { return }
        let location = min(selectedRange().location, storage.length - 1)
        if let paragraph = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle,
           let copy = paragraph.mutableCopy() as? NSMutableParagraphStyle {
            typingAttributes[.paragraphStyle] = copy
        }
    }

    private func link(at event: NSEvent) -> URL? {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else {
            return nil
        }
        let point = convert(event.locationInWindow, from: nil)
        let containerPoint = CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyphIndex = layoutManager.glyphIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        let glyphRect = layoutManager.boundingRect(
            forGlyphRange: NSRange(location: glyphIndex, length: 1),
            in: textContainer
        )
        guard glyphRect.insetBy(dx: -2, dy: -2).contains(containerPoint) else { return nil }
        let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        guard charIndex < storage.length else { return nil }
        if let url = storage.attribute(.link, at: charIndex, effectiveRange: nil) as? URL {
            return url
        }
        if let string = storage.attribute(.link, at: charIndex, effectiveRange: nil) as? String {
            return URL(string: string)
        }
        return nil
    }
}

/// Editeur NSTextView natif : gras, italique, souligne, barre, listes, alignement,
/// verification orthographique et correction automatique, liens cliquables, RTF.
struct RichTextEditor: NSViewRepresentable {
    @Binding var plainText: String
    @Binding var rtfData: Data?
    var fontSize: Double
    var noteID: UUID
    var controller: RichTextController?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let textView = RichTextView()
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.drawsBackground = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isAutomaticDataDetectionEnabled = true
        textView.isContinuousSpellCheckingEnabled = true
        textView.isGrammarCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = true
        NSSpellChecker.shared.automaticallyIdentifiesLanguages = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 2, height: 6)
        textView.textColor = NSColor.white.withAlphaComponent(0.90)
        textView.insertionPointColor = NSColor.white
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.white.withAlphaComponent(0.90)
        ]
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(calibratedRed: 0.48, green: 0.73, blue: 1.0, alpha: 1.0),
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]

        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        loadContent(into: textView)
        controller?.textView = textView
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? RichTextView else { return }
        context.coordinator.parent = self
        if controller?.textView !== textView {
            controller?.textView = textView
        }
        if context.coordinator.noteID != noteID {
            context.coordinator.noteID = noteID
            context.coordinator.isEditing = false
            loadContent(into: textView)
            return
        }
        if context.coordinator.isEditing { return }
        if textView.string != plainText {
            loadContent(into: textView)
        } else if rtfData == nil,
                  abs((textView.font?.pointSize ?? 0) - CGFloat(fontSize)) > 0.01 {
            loadContent(into: textView)
        }
    }

    private func loadContent(into textView: RichTextView) {
        if let data = rtfData,
           let attributed = NSAttributedString(rtf: data, documentAttributes: nil) {
            textView.textStorage?.setAttributedString(attributed)
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: NSColor.white.withAlphaComponent(0.90)
            ]
            textView.textStorage?.setAttributedString(NSAttributedString(string: plainText, attributes: attrs))
        }
        textView.isContinuousSpellCheckingEnabled = true
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        var isEditing = false
        var noteID: UUID?

        init(_ parent: RichTextEditor) {
            self.parent = parent
        }

        func textDidBeginEditing(_ notification: Notification) {
            isEditing = true
        }

        func textDidEndEditing(_ notification: Notification) {
            isEditing = false
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            applyLinkDetection(to: textView)
            let text = textView.string
            let fullRange = NSRange(location: 0, length: textView.attributedString().length)
            let rtf = textView.rtf(from: fullRange)
            DispatchQueue.main.async {
                self.parent.plainText = text
                self.parent.rtfData = rtf
            }
        }

        private func applyLinkDetection(to textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let text = storage.string
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
            guard fullRange.length > 0,
                  let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
                return
            }
            let matches = detector.matches(in: text, options: [], range: fullRange)
            storage.beginEditing()
            storage.removeAttribute(.link, range: fullRange)
            for match in matches {
                if let url = match.url {
                    storage.addAttribute(.link, value: url, range: match.range)
                }
            }
            storage.endEditing()
        }
    }
}
