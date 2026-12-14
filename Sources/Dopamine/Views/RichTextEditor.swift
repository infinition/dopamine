import SwiftUI
import AppKit

/// Editeur NSTextView natif : supporte Cmd+B, Cmd+I, Cmd+U, liens cliquables,
/// et persiste le formatage riche en RTF tout en synchronisant le texte brut.
struct RichTextEditor: NSViewRepresentable {
    @Binding var plainText: String
    @Binding var rtfData: Data?
    var fontSize: Double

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

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.drawsBackground = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isAutomaticDataDetectionEnabled = true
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

        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        loadContent(into: textView)
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if context.coordinator.isEditing { return }
        if textView.string != plainText {
            loadContent(into: textView)
        }
    }

    private func loadContent(into textView: NSTextView) {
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
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        var isEditing = false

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
            let text = textView.string
            let fullRange = NSRange(location: 0, length: textView.attributedString().length)
            let rtf = textView.rtf(from: fullRange)
            DispatchQueue.main.async {
                self.parent.plainText = text
                self.parent.rtfData = rtf
            }
        }
    }
}
