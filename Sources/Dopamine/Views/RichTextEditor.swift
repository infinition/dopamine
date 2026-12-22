import SwiftUI
import AppKit

enum RichListStyle {
    case bullet
    case numbered
    case checklist

    var markerFormat: NSTextList.MarkerFormat {
        switch self {
        case .bullet: return .disc
        case .numbered: return .decimal
        case .checklist: return .box
        }
    }
}

/// Gestion des listes avec marqueurs visibles.
/// AppKit sur macOS 14 et plus ne dessine plus les paragraphes bases sur NSTextList.
/// Les puces et numeros sont donc stockes dans le texte avec un retrait de paragraphe.
enum RichListSupport {
    struct Marker {
        let style: RichListStyle
        let length: Int
        let number: Int?
        let isChecked: Bool

        init(style: RichListStyle, length: Int, number: Int?, isChecked: Bool = false) {
            self.style = style
            self.length = length
            self.number = number
            self.isChecked = isChecked
        }
    }

    struct Paragraph {
        let range: NSRange
        let contentsEnd: Int
        let marker: Marker?
        let style: NSParagraphStyle?
    }

    static let bulletMarker = "\u{2022}\t"
    static let uncheckedMarker = "\u{2610}\t"
    static let checkedMarker = "\u{2611}\t"
    static let defaultTextColor = NSColor.white.withAlphaComponent(0.90)
    static let firstLineIndent: CGFloat = 12
    static let textIndent: CGFloat = 36

    static func markerString(for style: RichListStyle, number: Int, checked: Bool = false) -> String {
        switch style {
        case .bullet: return bulletMarker
        case .numbered: return "\(number).\t"
        case .checklist: return checked ? checkedMarker : uncheckedMarker
        }
    }

    static func marker(in string: NSString, paragraphStart: Int, contentsEnd: Int) -> Marker? {
        guard contentsEnd > paragraphStart else { return nil }
        if contentsEnd - paragraphStart >= 2 {
            let first = string.character(at: paragraphStart)
            if (first == 0x2610 || first == 0x2611),
               string.character(at: paragraphStart + 1) == 0x09 {
                return Marker(style: .checklist, length: 2, number: nil, isChecked: first == 0x2611)
            }
            if first == 0x2022,
               string.character(at: paragraphStart + 1) == 0x09 {
                return Marker(style: .bullet, length: 2, number: nil)
            }
        }
        var cursor = paragraphStart
        while cursor < contentsEnd {
            let character = string.character(at: cursor)
            if character >= 48 && character <= 57 {
                cursor += 1
            } else {
                break
            }
        }
        guard cursor > paragraphStart,
              cursor + 1 < contentsEnd,
              string.character(at: cursor) == 46,
              string.character(at: cursor + 1) == 0x09 else {
            return nil
        }
        let digits = string.substring(with: NSRange(location: paragraphStart, length: cursor - paragraphStart))
        return Marker(style: .numbered, length: cursor + 2 - paragraphStart, number: Int(digits))
    }

    static func legacyListStyle(from paragraphStyle: NSParagraphStyle?) -> RichListStyle? {
        guard let list = paragraphStyle?.textLists.first else { return nil }
        switch list.markerFormat {
        case .disc: return .bullet
        case .decimal: return .numbered
        case .box, .check: return .checklist
        default: return nil
        }
    }

    static func visibleParagraphStyle(from base: NSParagraphStyle?, listStyle: RichListStyle?) -> NSMutableParagraphStyle {
        let paragraph = (base?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        paragraph.textLists = []
        if listStyle != nil {
            paragraph.firstLineHeadIndent = firstLineIndent
            paragraph.headIndent = textIndent
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: textIndent, options: [:])]
        } else {
            paragraph.firstLineHeadIndent = 0
            paragraph.headIndent = 0
            paragraph.tabStops = []
        }
        return paragraph
    }

    static func paragraphs(in attributed: NSAttributedString, fallbackStyle: NSParagraphStyle? = nil) -> [Paragraph] {
        let string = attributed.string as NSString
        if string.length == 0 {
            let style = attributed.length > 0
                ? attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
                : fallbackStyle
            return [Paragraph(range: NSRange(location: 0, length: 0), contentsEnd: 0, marker: nil, style: style)]
        }
        var result: [Paragraph] = []
        var position = 0
        while position < string.length {
            var start = 0
            var end = 0
            var contentsEnd = 0
            string.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            let marker = marker(in: string, paragraphStart: start, contentsEnd: contentsEnd)
            let style = attributed.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle ?? fallbackStyle
            result.append(Paragraph(
                range: NSRange(location: start, length: end - start),
                contentsEnd: contentsEnd,
                marker: marker,
                style: style
            ))
            if end <= position { break }
            position = end
        }
        return result
    }

    static func textAttributes(
        from source: NSAttributedString?,
        fallback: [NSAttributedString.Key: Any]
    ) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let source, source.length > 0 {
            let sourceAttributes = source.attributes(at: 0, effectiveRange: nil)
            if let font = sourceAttributes[.font] { attributes[.font] = font }
            if let color = sourceAttributes[.foregroundColor] { attributes[.foregroundColor] = color }
            if let link = sourceAttributes[.link] { attributes[.link] = link }
        }
        if attributes[.font] == nil {
            attributes[.font] = fallback[.font] ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        }
        if attributes[.foregroundColor] == nil {
            attributes[.foregroundColor] = fallback[.foregroundColor] ?? defaultTextColor
        }
        return attributes
    }

    /// Longueur d'un marqueur de liste deja materialise dans le texte, avec tabulation initiale possible.
    static func legacyPrefixLength(in string: NSString, paragraphStart: Int, contentsEnd: Int) -> Int {
        var cursor = paragraphStart
        while cursor < contentsEnd && string.character(at: cursor) == 0x09 {
            cursor += 1
        }
        guard cursor < contentsEnd else { return 0 }
        if string.character(at: cursor) == 0x2022 {
            cursor += 1
        } else {
            let digitsStart = cursor
            while cursor < contentsEnd {
                let character = string.character(at: cursor)
                if character >= 48 && character <= 57 {
                    cursor += 1
                } else {
                    break
                }
            }
            guard cursor > digitsStart else { return 0 }
            if cursor < contentsEnd {
                let suffix = string.character(at: cursor)
                if suffix == 46 || suffix == 41 {
                    cursor += 1
                }
            }
        }
        guard cursor < contentsEnd, string.character(at: cursor) == 0x09 else { return 0 }
        cursor += 1
        return cursor - paragraphStart
    }

    /// Convertit les anciens paragraphes NSTextList en listes visibles avec marqueurs.
    static func normalizeLegacyLists(_ attributed: NSAttributedString) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: attributed)
        let string = mutable.string as NSString
        guard string.length > 0 else { return mutable }

        var paragraphs: [Paragraph] = []
        var position = 0
        while position < string.length {
            var start = 0
            var end = 0
            var contentsEnd = 0
            string.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            let marker = marker(in: string, paragraphStart: start, contentsEnd: contentsEnd)
            let style = mutable.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle
            paragraphs.append(Paragraph(
                range: NSRange(location: start, length: end - start),
                contentsEnd: contentsEnd,
                marker: marker,
                style: style
            ))
            if end <= position { break }
            position = end
        }

        var edits: [(paragraphIndex: Int, insertMarker: String?, stripLength: Int, style: RichListStyle)] = []
        var numberedCounter = 0
        var previousLegacy: RichListStyle? = nil
        for (index, paragraph) in paragraphs.enumerated() {
            let legacy = legacyListStyle(from: paragraph.style)
            if legacy == .numbered {
                numberedCounter = previousLegacy == .numbered ? numberedCounter + 1 : 1
            } else {
                numberedCounter = 0
            }
            previousLegacy = legacy

            guard let legacy else { continue }
            if paragraph.marker != nil {
                edits.append((index, nil, 0, legacy))
            } else {
                let markerText = markerString(
                    for: legacy,
                    number: max(1, numberedCounter)
                )
                let stripLength = legacyPrefixLength(
                    in: string,
                    paragraphStart: paragraph.range.location,
                    contentsEnd: paragraph.contentsEnd
                )
                edits.append((index, markerText, stripLength, legacy))
            }
        }

        for edit in edits.reversed() {
            let paragraph = paragraphs[edit.paragraphIndex]
            let location = paragraph.range.location
            let existingAttributed = mutable.attributedSubstring(from: NSRange(location: location, length: paragraph.range.length))
            let fallbackAttributes = location < mutable.length
                ? mutable.attributes(at: location, effectiveRange: nil)
                : [:]
            let markerAttributes = textAttributes(from: existingAttributed, fallback: fallbackAttributes)
            if edit.stripLength > 0 {
                mutable.deleteCharacters(in: NSRange(location: location, length: edit.stripLength))
            }
            var insertedLength = 0
            if let insertMarker = edit.insertMarker {
                let attributedMarker = NSAttributedString(string: insertMarker, attributes: markerAttributes)
                mutable.insert(attributedMarker, at: location)
                insertedLength = attributedMarker.length
            }
            let newStyle = visibleParagraphStyle(from: paragraph.style, listStyle: edit.style)
            let applyRange = NSRange(
                location: location,
                length: paragraph.range.length - edit.stripLength + insertedLength
            )
            if applyRange.length > 0 {
                mutable.addAttribute(.paragraphStyle, value: newStyle, range: applyRange)
            }
        }
        return mutable
    }

    static func isReadableOnDarkSurface(_ color: NSColor?) -> Bool {
        guard let color, color.type != .catalog, let srgb = color.usingColorSpace(.sRGB) else {
            return false
        }
        guard srgb.alphaComponent >= 0.5 else { return false }
        let luminance = 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent
        return luminance >= 0.70
    }

    /// Remplace les couleurs sombres/illisibles et retire les fonds opaques pour rester lisible sur le tiroir sombre.
    static func normalizeColorsForDarkEditor(_ attributed: NSAttributedString) -> (attributed: NSAttributedString, changed: Bool) {
        let fullRange = NSRange(location: 0, length: attributed.length)
        guard fullRange.length > 0 else { return (attributed, false) }

        var colorFixes: [NSRange] = []
        var backgroundRemovals: [NSRange] = []
        attributed.enumerateAttribute(.foregroundColor, in: fullRange, options: []) { value, range, _ in
            if !isReadableOnDarkSurface(value as? NSColor) {
                colorFixes.append(range)
            }
        }
        attributed.enumerateAttribute(.backgroundColor, in: fullRange, options: []) { value, range, _ in
            if value != nil {
                backgroundRemovals.append(range)
            }
        }
        guard !colorFixes.isEmpty || !backgroundRemovals.isEmpty else {
            return (attributed, false)
        }

        let mutable = NSMutableAttributedString(attributedString: attributed)
        for range in colorFixes {
            mutable.addAttribute(.foregroundColor, value: defaultTextColor, range: range)
        }
        for range in backgroundRemovals {
            mutable.removeAttribute(.backgroundColor, range: range)
        }
        return (mutable, true)
    }

    /// Nettoie le texte riche colle (couleurs, fond, police) tout en conservant gras, italique, souligne, barre, liens et listes.
    static func sanitizePastedAttributedString(_ source: NSAttributedString, baseFontSize: CGFloat) -> NSAttributedString {
        let normalizedLists = normalizeLegacyLists(source)
        let mutable = NSMutableAttributedString(attributedString: normalizedLists)
        let fullRange = NSRange(location: 0, length: mutable.length)
        guard fullRange.length > 0 else { return mutable }

        let manager = NSFontManager.shared
        let baseFont = NSFont.systemFont(ofSize: baseFontSize)
        var fontReplacements: [(NSRange, NSFont)] = []
        mutable.enumerateAttribute(.font, in: fullRange, options: []) { value, range, _ in
            var target = baseFont
            if let existing = value as? NSFont {
                let traits = manager.traits(of: existing)
                if traits.contains(.boldFontMask) {
                    target = manager.convert(target, toHaveTrait: .boldFontMask)
                }
                if traits.contains(.italicFontMask) {
                    target = manager.convert(target, toHaveTrait: .italicFontMask)
                }
            }
            fontReplacements.append((range, target))
        }

        for (range, font) in fontReplacements {
            mutable.addAttribute(.font, value: font, range: range)
        }
        mutable.addAttribute(.foregroundColor, value: defaultTextColor, range: fullRange)
        mutable.removeAttribute(.backgroundColor, range: fullRange)
        mutable.removeAttribute(.shadow, range: fullRange)
        mutable.removeAttribute(.strokeColor, range: fullRange)
        mutable.removeAttribute(.strokeWidth, range: fullRange)
        return mutable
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

    func toggleChecklist() {
        textView?.toggleList(.checklist)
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
        if modifiers.isEmpty && !hasMarkedText() {
            if event.keyCode == 36 || event.keyCode == 76 {
                if handleListReturn() { return }
            } else if event.keyCode == 51 {
                if handleListBackspace() { return }
            } else if event.characters == " " {
                if handleMarkdownListShortcut() { return }
            }
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if pasteSanitized(from: NSPasteboard.general) {
            return
        }
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        typingAttributes[.foregroundColor] = RichListSupport.defaultTextColor
        typingAttributes.removeValue(forKey: .backgroundColor)
        super.pasteAsPlainText(sender)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let ok = super.readSelection(from: pboard, type: type)
        if ok, let storage = textStorage, storage.length > 0 {
            let result = RichListSupport.normalizeColorsForDarkEditor(storage)
            if result.changed {
                let selection = selectedRange()
                storage.beginEditing()
                storage.setAttributedString(result.attributed)
                storage.endEditing()
                let safeLoc = min(selection.location, storage.length)
                let safeLen = min(selection.length, max(0, storage.length - safeLoc))
                setSelectedRange(NSRange(location: safeLoc, length: safeLen))
                didChangeText()
            }
            typingAttributes[.foregroundColor] = RichListSupport.defaultTextColor
            typingAttributes.removeValue(forKey: .backgroundColor)
        }
        return ok
    }

    @discardableResult
    func pasteSanitized(from pasteboard: NSPasteboard) -> Bool {
        let baseFontSize = (typingAttributes[.font] as? NSFont)?.pointSize ?? font?.pointSize ?? NSFont.systemFontSize
        guard let sanitized = Self.attributedStringForPaste(from: pasteboard, baseFontSize: baseFontSize, fallbackAttributes: typingAttributes) else {
            return false
        }
        return insertSanitizedAttributedString(sanitized, baseFontSize: baseFontSize)
    }

    @discardableResult
    func insertSanitizedAttributedString(_ sanitized: NSAttributedString, baseFontSize: CGFloat) -> Bool {
        guard let storage = textStorage else { return false }
        let selected = selectedRange()
        guard shouldChangeText(in: selected, replacementString: sanitized.string) else { return true }
        storage.beginEditing()
        storage.replaceCharacters(in: selected, with: sanitized)
        storage.endEditing()
        let newCaret = selected.location + sanitized.length
        setSelectedRange(NSRange(location: newCaret, length: 0))
        typingAttributes[.foregroundColor] = RichListSupport.defaultTextColor
        typingAttributes.removeValue(forKey: .backgroundColor)
        if typingAttributes[.font] == nil {
            typingAttributes[.font] = NSFont.systemFont(ofSize: baseFontSize)
        }
        didChangeText()
        return true
    }

    static func attributedStringForPaste(
        from pasteboard: NSPasteboard,
        baseFontSize: CGFloat,
        fallbackAttributes: [NSAttributedString.Key: Any] = [:]
    ) -> NSAttributedString? {
        if let rtfd = pasteboard.data(forType: .rtfd),
           let attributed = NSAttributedString(rtfd: rtfd, documentAttributes: nil) {
            return RichListSupport.sanitizePastedAttributedString(attributed, baseFontSize: baseFontSize)
        }
        if let rtf = pasteboard.data(forType: .rtf),
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            return RichListSupport.sanitizePastedAttributedString(attributed, baseFontSize: baseFontSize)
        }
        if let html = pasteboard.data(forType: .html),
           let attributed = try? NSAttributedString(
               data: html,
               options: [
                   .documentType: NSAttributedString.DocumentType.html,
                   .characterEncoding: String.Encoding.utf8.rawValue
               ],
               documentAttributes: nil
           ) {
            let trimmed: NSAttributedString
            let plain = pasteboard.string(forType: .string)
            if attributed.string.hasSuffix("\n"), plain?.hasSuffix("\n") != true {
                let mutable = NSMutableAttributedString(attributedString: attributed)
                mutable.deleteCharacters(in: NSRange(location: mutable.length - 1, length: 1))
                trimmed = mutable
            } else {
                trimmed = attributed
            }
            return RichListSupport.sanitizePastedAttributedString(trimmed, baseFontSize: baseFontSize)
        }
        if let plain = pasteboard.string(forType: .string) {
            var attrs = fallbackAttributes
            if attrs[.font] == nil {
                attrs[.font] = NSFont.systemFont(ofSize: baseFontSize)
            }
            attrs[.foregroundColor] = RichListSupport.defaultTextColor
            attrs.removeValue(forKey: .backgroundColor)
            return NSAttributedString(string: plain, attributes: attrs)
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        if let url = link(at: event) {
            NSWorkspace.shared.open(url)
            return
        }
        if let paragraphStart = checklistMarkerStart(at: event) {
            window?.makeFirstResponder(self)
            toggleChecklistMarker(at: paragraphStart)
            return
        }
        super.mouseDown(with: event)
    }

    private func checklistMarkerStart(at event: NSEvent) -> Int? {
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
        let string = storage.string as NSString
        guard charIndex < string.length else { return nil }
        var start = 0
        var end = 0
        var contentsEnd = 0
        string.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: charIndex, length: 0))
        guard charIndex == start else { return nil }
        guard let marker = RichListSupport.marker(in: string, paragraphStart: start, contentsEnd: contentsEnd),
              marker.style == .checklist else { return nil }
        return start
    }

    func toggleChecklistMarker(at paragraphStart: Int) {
        guard let storage = textStorage else { return }
        let string = storage.string as NSString
        guard paragraphStart >= 0, paragraphStart < string.length else { return }
        var start = 0
        var end = 0
        var contentsEnd = 0
        string.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: paragraphStart, length: 0))
        guard start == paragraphStart,
              let marker = RichListSupport.marker(in: string, paragraphStart: start, contentsEnd: contentsEnd),
              marker.style == .checklist else { return }
        let replacement = marker.isChecked ? RichListSupport.uncheckedMarker : RichListSupport.checkedMarker
        let markerRange = NSRange(location: start, length: marker.length)
        let attributes = storage.attributes(at: start, effectiveRange: nil)
        guard shouldChangeText(in: markerRange, replacementString: replacement) else { return }
        storage.replaceCharacters(in: markerRange, with: NSAttributedString(string: replacement, attributes: attributes))
        didChangeText()
        layoutManager?.invalidateDisplay(forCharacterRange: markerRange)
        needsDisplay = true
    }

    private func currentFont(at index: Int, preferTypingAttributes: Bool = false) -> NSFont {
        if preferTypingAttributes, let typingFont = typingAttributes[.font] as? NSFont {
            return typingFont
        }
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
        let baseFont = currentFont(at: range.location, preferTypingAttributes: range.length == 0)
        let hasTrait = manager.traits(of: baseFont).contains(trait)

        func converted(_ font: NSFont) -> NSFont {
            if hasTrait {
                return manager.convert(font, toNotHaveTrait: trait)
            }
            return manager.convert(font, toHaveTrait: trait)
        }

        let typingFont = converted(baseFont)

        if range.length > 0,
           let storage = textStorage,
           shouldChangeText(in: range, replacementString: nil) {
            var replacements: [(range: NSRange, font: NSFont)] = []
            storage.enumerateAttribute(.font, in: range, options: []) { value, subrange, _ in
                let font = (value as? NSFont) ?? baseFont
                replacements.append((subrange, converted(font)))
            }
            storage.beginEditing()
            for replacement in replacements {
                storage.addAttribute(.font, value: replacement.font, range: replacement.range)
            }
            storage.endEditing()
            didChangeText()
        }
        typingAttributes[.font] = typingFont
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
        let selected = selectedRange()

        if storage.length == 0 {
            insertEmptyListMarker(style, in: selected)
            return
        }

        guard let targetRange = paragraphRange(for: selected, in: storage) else { return }
        let original = storage.attributedSubstring(from: targetRange)
        let paragraphs = RichListSupport.paragraphs(in: original, fallbackStyle: defaultParagraphStyle)

        func currentStyle(of paragraph: RichListSupport.Paragraph) -> RichListStyle? {
            paragraph.marker?.style ?? RichListSupport.legacyListStyle(from: paragraph.style)
        }

        let allTarget = !paragraphs.isEmpty && paragraphs.allSatisfy { currentStyle(of: $0) == style }
        let convertToList = !allTarget

        var newMarkers: [String?] = []
        var number = 1
        for paragraph in paragraphs {
            if convertToList {
                switch style {
                case .bullet:
                    newMarkers.append(RichListSupport.bulletMarker)
                case .numbered:
                    newMarkers.append(RichListSupport.markerString(for: .numbered, number: number))
                    number += 1
                case .checklist:
                    let wasChecked = paragraph.marker?.style == .checklist && paragraph.marker?.isChecked == true
                    newMarkers.append(RichListSupport.markerString(for: .checklist, number: 1, checked: wasChecked))
                }
            } else {
                newMarkers.append(nil)
            }
        }

        let fallbackAttributes = typingAttributes.isEmpty
            ? [NSAttributedString.Key.font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)]
            : typingAttributes

        let replacement = NSMutableAttributedString()
        struct Mapping {
            let oldStart: Int
            let oldEnd: Int
            let oldMarkerLength: Int
            let newStart: Int
            let newMarkerLength: Int
        }
        var mappings: [Mapping] = []

        for (index, paragraph) in paragraphs.enumerated() {
            let piece = NSMutableAttributedString(attributedString: original.attributedSubstring(from: paragraph.range))
            let oldMarkerLength = paragraph.marker?.length ?? 0
            let sourceAttributes = RichListSupport.textAttributes(
                from: piece.length > oldMarkerLength ? piece : original,
                fallback: fallbackAttributes
            )
            if oldMarkerLength > 0 {
                piece.deleteCharacters(in: NSRange(location: 0, length: oldMarkerLength))
            }
            let newMarker = newMarkers[index]
            if let newMarker {
                let marker = NSAttributedString(string: newMarker, attributes: sourceAttributes)
                piece.insert(marker, at: 0)
            }
            if piece.length > 0 {
                let paragraphStyle = RichListSupport.visibleParagraphStyle(
                    from: paragraph.style,
                    listStyle: newMarker != nil ? style : nil
                )
                piece.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: piece.length))
            }
            mappings.append(Mapping(
                oldStart: paragraph.range.location,
                oldEnd: paragraph.range.location + paragraph.range.length,
                oldMarkerLength: oldMarkerLength,
                newStart: replacement.length,
                newMarkerLength: newMarker?.utf16.count ?? 0
            ))
            replacement.append(piece)
        }

        guard shouldChangeText(in: targetRange, replacementString: replacement.string) else { return }

        func mapOffset(_ absoluteOffset: Int) -> Int {
            let offset = max(0, min(absoluteOffset - targetRange.location, targetRange.length))
            for mapping in mappings {
                if offset <= mapping.oldStart {
                    return targetRange.location + mapping.newStart + max(0, offset - mapping.oldStart)
                }
                if offset <= mapping.oldStart + mapping.oldMarkerLength {
                    return targetRange.location + mapping.newStart + mapping.newMarkerLength
                }
                if offset <= mapping.oldEnd {
                    return targetRange.location + mapping.newStart + mapping.newMarkerLength
                        + (offset - mapping.oldStart - mapping.oldMarkerLength)
                }
            }
            return targetRange.location + replacement.length
        }

        let mappedStart = mapOffset(selected.location)
        let mappedEnd = mapOffset(selected.location + selected.length)

        storage.beginEditing()
        storage.replaceCharacters(in: targetRange, with: replacement)
        storage.endEditing()
        setSelectedRange(NSRange(location: mappedStart, length: max(0, mappedEnd - mappedStart)))
        syncTypingParagraphStyle(from: storage)
        didChangeText()
        let safeInvalidation = NSRange(
            location: min(targetRange.location, storage.length),
            length: min(replacement.length, max(0, storage.length - min(targetRange.location, storage.length)))
        )
        layoutManager?.invalidateDisplay(forCharacterRange: safeInvalidation)
        needsDisplay = true
    }

    private func insertEmptyListMarker(_ style: RichListStyle, in range: NSRange) {
        guard let storage = textStorage else { return }
        let marker = RichListSupport.markerString(for: style, number: 1)
        var attributes = typingAttributes
        if attributes[.font] == nil {
            attributes[.font] = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        }
        if attributes[.foregroundColor] == nil {
            attributes[.foregroundColor] = textColor ?? NSColor.white.withAlphaComponent(0.90)
        }
        let attributedMarker = NSMutableAttributedString(string: marker, attributes: attributes)
        let paragraphStyle = RichListSupport.visibleParagraphStyle(
            from: attributes[.paragraphStyle] as? NSParagraphStyle ?? defaultParagraphStyle,
            listStyle: style
        )
        attributedMarker.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: attributedMarker.length))
        guard shouldChangeText(in: range, replacementString: marker) else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: attributedMarker)
        storage.endEditing()
        setSelectedRange(NSRange(location: range.location + attributedMarker.length, length: 0))
        typingAttributes[.paragraphStyle] = paragraphStyle
        syncTypingParagraphStyle(from: storage)
        didChangeText()
    }

    private func listParagraphAtCaret() -> (paragraph: RichListSupport.Paragraph, caret: Int)? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let selected = selectedRange()
        guard selected.length == 0 else { return nil }
        let string = storage.string as NSString
        let caret = min(max(selected.location, 0), string.length)
        if caret == string.length, string.character(at: string.length - 1) == 10 {
            return nil
        }
        let probe = min(caret, string.length - 1)
        var start = 0
        var end = 0
        var contentsEnd = 0
        string.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: probe, length: 0))
        let marker = RichListSupport.marker(in: string, paragraphStart: start, contentsEnd: contentsEnd)
        let style = storage.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle
        let paragraph = RichListSupport.Paragraph(
            range: NSRange(location: start, length: end - start),
            contentsEnd: contentsEnd,
            marker: marker,
            style: style
        )
        return (paragraph, caret)
    }

    private func removeListMarker(from paragraph: RichListSupport.Paragraph) {
        guard let storage = textStorage, let marker = paragraph.marker else { return }
        let wasNumbered = marker.style == .numbered
        let markerRange = NSRange(location: paragraph.range.location, length: marker.length)
        guard shouldChangeText(in: markerRange, replacementString: "") else { return }
        let plainStyle = RichListSupport.visibleParagraphStyle(from: paragraph.style, listStyle: nil)
        storage.beginEditing()
        storage.replaceCharacters(in: markerRange, with: "")
        let remainingLength = max(0, min(paragraph.range.length - marker.length, storage.length - paragraph.range.location))
        let remainingRange = NSRange(location: paragraph.range.location, length: remainingLength)
        if remainingRange.length > 0 {
            storage.addAttribute(.paragraphStyle, value: plainStyle, range: remainingRange)
        }
        storage.endEditing()
        setSelectedRange(NSRange(location: paragraph.range.location, length: 0))
        if wasNumbered {
            let nextParagraphLocation = paragraph.range.location + remainingLength
            if nextParagraphLocation < storage.length {
                renumberContiguousNumberedList(around: nextParagraphLocation, notifyDelegate: false)
            }
        }
        typingAttributes[.paragraphStyle] = plainStyle
        didChangeText()
        layoutManager?.invalidateDisplay(forCharacterRange: remainingRange)
        needsDisplay = true
    }

    private func handleListReturn() -> Bool {
        guard let context = listParagraphAtCaret(),
              let marker = context.paragraph.marker else { return false }
        let paragraph = context.paragraph
        let contentStart = paragraph.range.location + marker.length
        if context.caret < contentStart {
            return false
        }
        let content = (string as NSString).substring(with: NSRange(location: contentStart, length: max(0, paragraph.contentsEnd - contentStart)))
        let contentIsEmpty = content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if contentIsEmpty {
            removeListMarker(from: paragraph)
            return true
        }

        let nextMarker: String
        switch marker.style {
        case .bullet:
            nextMarker = RichListSupport.bulletMarker
        case .numbered:
            nextMarker = RichListSupport.markerString(for: .numbered, number: (marker.number ?? 1) + 1)
        case .checklist:
            nextMarker = RichListSupport.uncheckedMarker
        }
        let insertion = "\n" + nextMarker
        guard let storage = textStorage else { return false }
        let selected = selectedRange()
        let fallbackAttributes = RichListSupport.textAttributes(
            from: paragraph.range.location < storage.length
                ? storage.attributedSubstring(from: NSRange(location: paragraph.range.location, length: min(paragraph.range.length, max(1, context.caret - paragraph.range.location))))
                : nil,
            fallback: typingAttributes
        )
        let paragraphStyle = RichListSupport.visibleParagraphStyle(from: paragraph.style, listStyle: marker.style)
        let attributedInsertion = NSMutableAttributedString(string: insertion, attributes: fallbackAttributes)
        attributedInsertion.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: attributedInsertion.length))
        guard shouldChangeText(in: selected, replacementString: insertion) else { return true }
        storage.beginEditing()
        storage.replaceCharacters(in: selected, with: attributedInsertion)
        storage.endEditing()
        let newCaret = selected.location + attributedInsertion.length
        setSelectedRange(NSRange(location: newCaret, length: 0))
        if marker.style == .numbered {
            renumberContiguousNumberedList(around: paragraph.range.location, notifyDelegate: false)
        }
        typingAttributes[.paragraphStyle] = paragraphStyle
        syncTypingParagraphStyle(from: storage)
        didChangeText()
        return true
    }

    private func handleListBackspace() -> Bool {
        guard let context = listParagraphAtCaret(),
              let marker = context.paragraph.marker else { return false }
        let paragraph = context.paragraph
        let afterMarker = paragraph.range.location + marker.length
        guard context.caret == afterMarker else { return false }
        removeListMarker(from: paragraph)
        return true
    }

    @discardableResult
    func handleMarkdownListShortcut() -> Bool {
        guard let storage = textStorage, storage.length > 0 else { return false }
        let selected = selectedRange()
        guard selected.length == 0 else { return false }
        let nsString = storage.string as NSString
        let caret = min(max(selected.location, 0), nsString.length)
        guard caret > 0 else { return false }
        let probe = min(caret - 1, nsString.length - 1)
        var start = 0
        var end = 0
        var contentsEnd = 0
        nsString.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: probe, length: 0))
        guard caret > start, caret <= contentsEnd else { return false }
        guard RichListSupport.marker(in: nsString, paragraphStart: start, contentsEnd: contentsEnd) == nil else {
            return false
        }

        let prefixRange = NSRange(location: start, length: caret - start)
        let prefix = nsString.substring(with: prefixRange)

        let targetStyle: RichListStyle
        let markerText: String
        switch prefix {
        case "-", "*":
            targetStyle = .bullet
            markerText = RichListSupport.bulletMarker
        case "1.":
            targetStyle = .numbered
            markerText = RichListSupport.markerString(for: .numbered, number: 1)
        case "[]", "[ ]":
            targetStyle = .checklist
            markerText = RichListSupport.uncheckedMarker
        case "[x]", "[X]":
            targetStyle = .checklist
            markerText = RichListSupport.checkedMarker
        default:
            return false
        }

        let baseStyle = storage.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle ?? defaultParagraphStyle
        let paragraphStyle = RichListSupport.visibleParagraphStyle(from: baseStyle, listStyle: targetStyle)
        let attributes = RichListSupport.textAttributes(
            from: storage.attributedSubstring(from: prefixRange),
            fallback: typingAttributes
        )
        let replacement = NSMutableAttributedString(string: markerText, attributes: attributes)
        replacement.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: replacement.length))

        guard shouldChangeText(in: prefixRange, replacementString: markerText) else { return false }
        storage.beginEditing()
        storage.replaceCharacters(in: prefixRange, with: replacement)
        let newParagraphLength = max(0, min(end - start - prefixRange.length + replacement.length, storage.length - start))
        if newParagraphLength > 0 {
            storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: start, length: newParagraphLength))
        }
        storage.endEditing()
        setSelectedRange(NSRange(location: start + replacement.length, length: 0))
        if targetStyle == .numbered {
            renumberContiguousNumberedList(around: start, notifyDelegate: false)
        }
        typingAttributes[.paragraphStyle] = paragraphStyle
        syncTypingParagraphStyle(from: storage)
        didChangeText()
        needsDisplay = true
        return true
    }

    private func renumberContiguousNumberedList(around location: Int, notifyDelegate: Bool = true) {
        guard let storage = textStorage, storage.length > 0 else { return }
        let paragraphs = RichListSupport.paragraphs(in: storage, fallbackStyle: defaultParagraphStyle)
        let clampedLocation = min(max(location, 0), max(0, storage.length - 1))
        guard let pivotIndex = paragraphs.firstIndex(where: { paragraph in
            let end = paragraph.range.location + max(1, paragraph.range.length)
            return clampedLocation >= paragraph.range.location && clampedLocation < end
        }), paragraphs[pivotIndex].marker?.style == .numbered else { return }

        var runStart = pivotIndex
        while runStart > 0 && paragraphs[runStart - 1].marker?.style == .numbered {
            runStart -= 1
        }
        var runEnd = pivotIndex
        while runEnd + 1 < paragraphs.count && paragraphs[runEnd + 1].marker?.style == .numbered {
            runEnd += 1
        }

        var edits: [(range: NSRange, newMarker: String, style: NSParagraphStyle?)] = []
        for (offset, index) in (runStart...runEnd).enumerated() {
            let paragraph = paragraphs[index]
            guard let marker = paragraph.marker, marker.style == .numbered else { continue }
            let expectedNumber = offset + 1
            if marker.number != expectedNumber {
                edits.append((
                    range: NSRange(location: paragraph.range.location, length: marker.length),
                    newMarker: RichListSupport.markerString(for: .numbered, number: expectedNumber),
                    style: paragraph.style
                ))
            }
        }
        guard !edits.isEmpty else { return }

        var caret = selectedRange().location
        var selectionLength = selectedRange().length
        storage.beginEditing()
        for edit in edits.reversed() {
            let attributes = storage.attributes(at: edit.range.location, effectiveRange: nil)
            let replacement = NSAttributedString(string: edit.newMarker, attributes: attributes)
            let delta = replacement.length - edit.range.length
            storage.replaceCharacters(in: edit.range, with: replacement)
            if edit.range.location < caret {
                caret += delta
            } else if edit.range.location < caret + selectionLength {
                selectionLength += delta
            }
        }
        storage.endEditing()
        let safeLoc = min(max(0, caret), storage.length)
        let safeLen = min(max(0, selectionLength), storage.length - safeLoc)
        setSelectedRange(NSRange(location: safeLoc, length: safeLen))
        if notifyDelegate {
            didChangeText()
        }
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
        let location = min(max(selected.location, 0), string.length)
        if selected.length == 0, location == string.length, string.character(at: string.length - 1) == 10 {
            return NSRange(location: string.length, length: 0)
        }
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

/// ScrollView notifiant son layout pour restaurer exactement le scroll et le curseur apres reouverture.
final class ViewportScrollView: NSScrollView {
    var onDidLayout: ((ViewportScrollView) -> Void)?

    override func layout() {
        super.layout()
        if let textView = documentView as? NSTextView {
            let clipSize = contentSize
            if clipSize.width > 0 {
                if abs(textView.minSize.height - clipSize.height) > 0.5 {
                    textView.minSize = NSSize(width: 0, height: clipSize.height)
                }
                if abs(textView.frame.width - clipSize.width) > 0.5 || textView.frame.height < clipSize.height {
                    var frame = textView.frame
                    frame.size.width = clipSize.width
                    if frame.size.height < clipSize.height {
                        frame.size.height = clipSize.height
                    }
                    textView.frame = frame
                }
            }
        }
        onDidLayout?(self)
    }
}

/// Editeur NSTextView natif : gras, italique, souligne, barre, listes, alignement,
/// verification orthographique et correction automatique, liens cliquables, RTF.
struct RichTextEditor: NSViewRepresentable {
    var plainText: String
    var rtfData: Data?
    var fontSize: Double
    var noteID: UUID
    var controller: RichTextController?
    var initialViewport: NoteViewportState? = nil
    var isTransitionAnimating: Bool = false
    var canCaptureViewport: () -> Bool = { true }
    var onViewportChange: ((UUID, NoteViewportState) -> Void)? = nil
    var onCommit: (UUID, String, Data?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ViewportScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.contentView.postsBoundsChangedNotifications = true

        let textView = RichTextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.drawsBackground = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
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
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)

        context.coordinator.noteID = noteID
        context.coordinator.appliedFontSize = fontSize
        context.coordinator.lastSeenPlainText = plainText
        context.coordinator.lastSeenRTFData = rtfData
        context.coordinator.lastPublishedRTFData = rtfData
        if loadContent(into: textView) {
            context.coordinator.publish(from: textView, for: noteID)
        } else if rtfData == nil && !plainText.isEmpty {
            context.coordinator.scheduleLinkDetection(on: textView, for: noteID)
        }
        controller?.textView = textView
        scrollView.documentView = textView
        context.coordinator.attachScrollView(scrollView, textView: textView)
        context.coordinator.beginViewportRestoration(initialViewport)
        scrollView.onDidLayout = { [weak coordinator = context.coordinator, weak textView] sv in
            guard let coordinator, let textView else { return }
            coordinator.applyPendingViewportIfReady(scrollView: sv, textView: textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? RichTextView else { return }
        context.coordinator.parent = self
        if controller?.textView !== textView {
            controller?.textView = textView
        }
        let coordinator = context.coordinator
        if coordinator.noteID != noteID {
            coordinator.detachPendingCommitForNoteSwitch()
            coordinator.cancelPendingWork()
            coordinator.inFlightCommits.removeAll()
            coordinator.noteID = noteID
            coordinator.appliedFontSize = fontSize
            coordinator.lastSeenPlainText = plainText
            coordinator.lastSeenRTFData = rtfData
            coordinator.lastPublishedRTFData = rtfData
            coordinator.isLoadingContent = true
            let migrated = loadContent(into: textView)
            coordinator.isLoadingContent = false
            if migrated {
                coordinator.publish(from: textView, for: noteID)
            } else if rtfData == nil && !plainText.isEmpty {
                coordinator.scheduleLinkDetection(on: textView, for: noteID)
            }
            coordinator.beginViewportRestoration(initialViewport)
            coordinator.applyPendingViewportIfReady(scrollView: scrollView, textView: textView)
            return
        }

        // Si l'animation d'ouverture (untuck) vient de se terminer, verrouille une derniere fois le viewport.
        coordinator.applyPendingViewportIfReady(scrollView: scrollView, textView: textView)

        if abs(coordinator.appliedFontSize - fontSize) > 0.01 {
            let previousSize = coordinator.appliedFontSize
            coordinator.appliedFontSize = fontSize
            Self.applyFontSizeChange(from: previousSize, to: fontSize, on: textView)
            coordinator.publish(from: textView, for: noteID)
            return
        }

        syncExternalContentIfNeeded(into: textView, coordinator: coordinator)
    }

    func syncExternalContentIfNeeded(into textView: RichTextView, coordinator: Coordinator) {
        if let matchIndex = coordinator.inFlightCommits.firstIndex(where: {
            $0.plainText == plainText && $0.rtfData == rtfData
        }) {
            coordinator.inFlightCommits.removeFirst(matchIndex + 1)
            coordinator.lastSeenPlainText = plainText
            coordinator.lastSeenRTFData = rtfData
            return
        }

        let storeChanged = plainText != coordinator.lastSeenPlainText || rtfData != coordinator.lastSeenRTFData
        guard storeChanged else {
            return
        }

        coordinator.lastSeenPlainText = plainText
        coordinator.lastSeenRTFData = rtfData

        let matchesEditor = plainText == textView.string && rtfData == coordinator.lastPublishedRTFData
        guard !matchesEditor else {
            coordinator.inFlightCommits.removeAll()
            return
        }

        coordinator.cancelPendingCommit()
        coordinator.cancelPendingWork()
        coordinator.inFlightCommits.removeAll()
        let selection = textView.selectedRange()
        let wasFirstResponder = textView.window?.firstResponder === textView
        coordinator.isLoadingContent = true
        loadContent(into: textView)
        coordinator.isLoadingContent = false
        coordinator.lastPublishedRTFData = rtfData
        if wasFirstResponder {
            let newLength = (textView.string as NSString).length
            let location = min(selection.location, newLength)
            let length = min(selection.length, newLength - location)
            textView.setSelectedRange(NSRange(location: location, length: length))
        }
        coordinator.scheduleLinkDetection(on: textView, for: noteID)
    }

    static func applyFontSizeChange(from oldSize: Double, to newSize: Double, on textView: NSTextView) {
        let ratio = oldSize > 0 ? CGFloat(newSize / oldSize) : 1.0
        let targetFont = NSFont.systemFont(ofSize: newSize)
        if let typingFont = textView.typingAttributes[.font] as? NSFont {
            let scaled = max(9.0, min(32.0, (typingFont.pointSize * ratio * 2).rounded() / 2))
            textView.typingAttributes[.font] = NSFontManager.shared.convert(typingFont, toSize: scaled)
        } else {
            textView.typingAttributes[.font] = targetFont
        }
        guard let storage = textView.textStorage, storage.length > 0 else {
            textView.font = targetFont
            return
        }
        let fullRange = NSRange(location: 0, length: storage.length)
        var replacements: [(NSRange, NSFont)] = []
        storage.enumerateAttribute(.font, in: fullRange, options: []) { value, range, _ in
            if let existing = value as? NSFont {
                let scaled = max(9.0, min(32.0, (existing.pointSize * ratio * 2).rounded() / 2))
                replacements.append((range, NSFontManager.shared.convert(existing, toSize: scaled)))
            } else {
                replacements.append((range, targetFont))
            }
        }
        storage.beginEditing()
        for (range, font) in replacements {
            storage.addAttribute(.font, value: font, range: range)
        }
        storage.endEditing()
    }

    static func applyViewportState(
        _ state: NoteViewportState,
        to scrollView: NSScrollView,
        textView: NSTextView,
        restoreSelection: Bool,
        focusIfMeaningful: Bool
    ) {
        if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }

        if restoreSelection {
            let length = (textView.string as NSString).length
            let loc = min(max(0, state.selectionLocation), length)
            let len = min(max(0, state.selectionLength), max(0, length - loc))
            let targetRange = NSRange(location: loc, length: len)
            if textView.selectedRange() != targetRange {
                textView.setSelectedRange(targetRange)
            }
            let hasSavedPosition = state.scrollY > 0.5 || state.selectionLocation > 0 || state.selectionLength > 0
            if focusIfMeaningful,
               hasSavedPosition,
               let window = scrollView.window,
               window.isKeyWindow,
               window.firstResponder !== textView {
                window.makeFirstResponder(textView)
                textView.setSelectedRange(targetRange)
            }
        }

        let docHeight = textView.frame.height
        let clipHeight = scrollView.contentView.bounds.height
        let maxScrollY = max(0, docHeight - clipHeight)
        let targetY = min(max(0, CGFloat(state.scrollY)), maxScrollY)
        if abs(scrollView.contentView.bounds.origin.y - targetY) > 0.5 {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    @discardableResult
    private func loadContent(into textView: RichTextView) -> Bool {
        var migrated = false
        if let data = rtfData,
           let attributed = NSAttributedString(rtf: data, documentAttributes: nil) {
            let normalizedLists = RichListSupport.normalizeLegacyLists(attributed)
            let normalizedColors = RichListSupport.normalizeColorsForDarkEditor(normalizedLists)
            migrated = !normalizedLists.isEqual(to: attributed) || normalizedColors.changed
            textView.textStorage?.setAttributedString(normalizedColors.attributed)
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: RichListSupport.defaultTextColor
            ]
            textView.textStorage?.setAttributedString(NSAttributedString(string: plainText, attributes: attrs))
        }
        textView.typingAttributes[.font] = NSFont.systemFont(ofSize: fontSize)
        textView.typingAttributes[.foregroundColor] = RichListSupport.defaultTextColor
        textView.typingAttributes.removeValue(forKey: .backgroundColor)
        textView.isContinuousSpellCheckingEnabled = true
        return migrated
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        struct LocalCommitSnapshot: Equatable {
            let plainText: String
            let rtfData: Data?
        }

        private static let linkDetector = try? NSDataDetector(
            types: NSTextCheckingResult.CheckingType.link.rawValue
        )

        var parent: RichTextEditor
        var noteID: UUID?
        var appliedFontSize: Double
        var lastSeenPlainText: String
        var lastSeenRTFData: Data?
        var lastPublishedRTFData: Data?
        var inFlightCommits: [LocalCommitSnapshot] = []
        var isLoadingContent = false
        private weak var attachedScrollView: NSScrollView?
        private weak var attachedTextView: NSTextView?
        private let observerBag = NotificationObserverBag()
        private var pendingViewport: NoteViewportState?
        private var didRestoreSelection = false
        private var isApplyingViewport = false
        private var settleViewportWorkItem: DispatchWorkItem?
        private var pendingCommitWorkItem: DispatchWorkItem?
        private var linkDetectionWorkItem: DispatchWorkItem?
        private var isApplyingLinkDetection = false

        init(_ parent: RichTextEditor) {
            self.parent = parent
            self.appliedFontSize = parent.fontSize
            self.lastSeenPlainText = parent.plainText
            self.lastSeenRTFData = parent.rtfData
            self.lastPublishedRTFData = parent.rtfData
        }

        func cancelPendingCommit() {
            pendingCommitWorkItem?.cancel()
            pendingCommitWorkItem = nil
        }

        func detachPendingCommitForNoteSwitch() {
            pendingCommitWorkItem = nil
        }

        func cancelPendingWork() {
            linkDetectionWorkItem?.cancel()
            linkDetectionWorkItem = nil
            settleViewportWorkItem?.cancel()
            settleViewportWorkItem = nil
        }

        func attachScrollView(_ scrollView: NSScrollView, textView: NSTextView) {
            attachedScrollView = scrollView
            attachedTextView = textView
            observerBag.removeAll()
            let nc = NotificationCenter.default

            observerBag.add(
                nc.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: scrollView.contentView,
                    queue: .main
                ) { [weak self] _ in
                    self?.recordCurrentViewportIfAllowed()
                },
                to: nc
            )

            observerBag.add(
                nc.addObserver(
                    forName: NSScrollView.willStartLiveScrollNotification,
                    object: scrollView,
                    queue: .main
                ) { [weak self] _ in
                    // L'utilisateur scrolle manuellement : on arrete toute restauration en cours.
                    self?.clearPendingViewport()
                },
                to: nc
            )
        }

        func beginViewportRestoration(_ state: NoteViewportState?) {
            settleViewportWorkItem?.cancel()
            settleViewportWorkItem = nil
            pendingViewport = state
            didRestoreSelection = false
        }

        private func clearPendingViewport() {
            settleViewportWorkItem?.cancel()
            settleViewportWorkItem = nil
            pendingViewport = nil
        }

        func applyPendingViewportIfReady(scrollView: NSScrollView, textView: NSTextView) {
            guard let target = pendingViewport else { return }
            guard scrollView.window != nil,
                  scrollView.bounds.width > 40,
                  scrollView.bounds.height > 40 else { return }

            isApplyingViewport = true
            RichTextEditor.applyViewportState(
                target,
                to: scrollView,
                textView: textView,
                restoreSelection: !didRestoreSelection,
                focusIfMeaningful: true
            )
            didRestoreSelection = true
            isApplyingViewport = false

            // Tant que l'animation d'untuck est en cours, on maintient la cible sur chaque passe de layout.
            // Une fois l'animation terminee, on stabilise une derniere fois au tour suivant puis on libere.
            if parent.canCaptureViewport(), settleViewportWorkItem == nil {
                let item = DispatchWorkItem { [weak self, weak scrollView, weak textView] in
                    guard let self, let scrollView, let textView, let finalTarget = self.pendingViewport else { return }
                    self.isApplyingViewport = true
                    RichTextEditor.applyViewportState(
                        finalTarget,
                        to: scrollView,
                        textView: textView,
                        restoreSelection: false,
                        focusIfMeaningful: true
                    )
                    self.isApplyingViewport = false
                    self.pendingViewport = nil
                    self.settleViewportWorkItem = nil
                }
                settleViewportWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
            }
        }

        private func recordCurrentViewportIfAllowed() {
            guard !isApplyingViewport,
                  !isLoadingContent,
                  !isApplyingLinkDetection,
                  pendingViewport == nil,
                  parent.canCaptureViewport(),
                  let currentNoteID = noteID,
                  let scrollView = attachedScrollView,
                  let textView = attachedTextView,
                  scrollView.window != nil,
                  scrollView.bounds.height > 40 else { return }

            let sel = textView.selectedRange()
            let scrollY = Double(max(0, scrollView.contentView.bounds.origin.y))
            let state = NoteViewportState(
                scrollY: scrollY,
                selectionLocation: sel.location,
                selectionLength: sel.length
            )
            parent.onViewportChange?(currentNoteID, state)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            recordCurrentViewportIfAllowed()
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingLinkDetection,
                  let textView = notification.object as? NSTextView,
                  let currentNoteID = noteID else { return }
            clearPendingViewport()
            recordCurrentViewportIfAllowed()
            scheduleLinkDetection(on: textView, for: currentNoteID)
            publish(from: textView, for: currentNoteID)
        }

        func publish(from textView: NSTextView, for targetID: UUID) {
            let text = textView.string
            let fullRange = NSRange(location: 0, length: textView.attributedString().length)
            let rtf = textView.rtf(from: fullRange)
            lastPublishedRTFData = rtf
            pendingCommitWorkItem?.cancel()
            let snapshot = LocalCommitSnapshot(plainText: text, rtfData: rtf)
            let commit = parent.onCommit
            let item = DispatchWorkItem { [weak self] in
                if let self, self.noteID == targetID {
                    self.pendingCommitWorkItem = nil
                    if self.inFlightCommits.count >= 32 {
                        self.inFlightCommits.removeFirst(self.inFlightCommits.count - 31)
                    }
                    self.inFlightCommits.append(snapshot)
                }
                commit(targetID, text, rtf)
            }
            pendingCommitWorkItem = item
            DispatchQueue.main.async(execute: item)
        }

        func scheduleLinkDetection(on textView: NSTextView, for targetID: UUID) {
            linkDetectionWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView, self.noteID == targetID else { return }
                self.applyLinkDetection(to: textView, for: targetID)
            }
            linkDetectionWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
        }

        private func applyLinkDetection(to textView: NSTextView, for targetID: UUID) {
            guard let storage = textView.textStorage,
                  let detector = Self.linkDetector else { return }
            let text = storage.string
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
            guard fullRange.length > 0 else { return }

            let matches = detector.matches(in: text, options: [], range: fullRange)
            let desiredLinks: [(NSRange, URL)] = matches.compactMap { match in
                guard let url = match.url else { return nil }
                return (match.range, url)
            }

            var existingLinks: [(NSRange, URL)] = []
            storage.enumerateAttribute(.link, in: fullRange, options: []) { value, range, _ in
                if let url = value as? URL {
                    existingLinks.append((range, url))
                } else if let str = value as? String, let url = URL(string: str) {
                    existingLinks.append((range, url))
                }
            }

            let sameCount = existingLinks.count == desiredLinks.count
            let isUnchanged = sameCount && zip(existingLinks, desiredLinks).allSatisfy { lhs, rhs in
                NSEqualRanges(lhs.0, rhs.0) && lhs.1 == rhs.1
            }
            if isUnchanged { return }

            isApplyingLinkDetection = true
            defer { isApplyingLinkDetection = false }
            storage.beginEditing()
            storage.removeAttribute(.link, range: fullRange)
            for (range, url) in desiredLinks {
                storage.addAttribute(.link, value: url, range: range)
            }
            storage.endEditing()
            publish(from: textView, for: targetID)
        }
    }
}
