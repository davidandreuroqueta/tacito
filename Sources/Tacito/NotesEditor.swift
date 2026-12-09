import AppKit
import TacitoCore

final class NotesEditor: NSTextView {
    static let pathKey = NSAttributedString.Key("tacito.screenshot")
    static let margin: CGFloat = 46

    var onImage: ((NSImage) -> String?)?
    var onChange: ((String) -> Void)?
    var times: () -> [Double] = { [] }
    var timeFormat: (Double) -> String = { Notes.timestamp($0) }
    private var folder: URL?
    private var restyling = false

    static func create() -> NotesEditor {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        let editor = NotesEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 400), textContainer: container)
        editor.minSize = NSSize(width: 0, height: 0)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.isRichText = true
        editor.importsGraphics = true
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isContinuousSpellCheckingEnabled = true
        editor.textContainerInset = NSSize(width: 4, height: 10)
        editor.drawsBackground = true
        editor.backgroundColor = .textBackgroundColor
        editor.typingAttributes = NotesEditor.base
        editor.registerForDraggedTypes([.png, .tiff, .fileURL])
        return editor
    }

    func load(markdown: String, folder: URL) {
        self.folder = folder
        let text = NSMutableAttributedString(string: NotesEditor.normalize(markdown), attributes: NotesEditor.base)
        let pattern = try! NSRegularExpression(pattern: Notes.screenshotLinkPattern)
        let content = text.string as NSString
        for match in pattern.matches(in: text.string, range: NSRange(location: 0, length: content.length)).reversed() {
            let path = content.substring(with: match.range(at: 1))
            guard let image = NSImage(contentsOf: folder.appendingPathComponent(path)) else { continue }
            text.replaceCharacters(in: match.range, with: attachment(image, path: path))
        }
        textStorage?.setAttributedString(text)
        restyle()
        undoManager?.removeAllActions()
    }

    func markdown() -> String {
        guard let storage = textStorage else { return "" }
        var out = ""
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            if let path = attributes[NotesEditor.pathKey] as? String, attributes[.attachment] != nil {
                out += "![](\(path))"
            } else {
                out += (storage.string as NSString).substring(with: range).replacingOccurrences(
                    of: "\u{FFFC}", with: "")
            }
        }
        return out
    }

    private func attachment(_ image: NSImage, path: String) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        let width = max(120, (enclosingScrollView?.contentSize.width ?? 320) - NotesEditor.margin - 24)
        let scale = min(1, width / max(1, image.size.width))
        attachment.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        let text = NSMutableAttributedString(attachment: attachment)
        text.addAttributes(NotesEditor.base, range: NSRange(location: 0, length: text.length))
        text.addAttribute(NotesEditor.pathKey, value: path, range: NSRange(location: 0, length: text.length))
        return text
    }

    func insertImage(_ image: NSImage) {
        guard let path = onImage?(image) else {
            NSSound.beep()
            return
        }
        let selection = selectedRange()
        let insertion = NSMutableAttributedString()
        let before =
            selection.location > 0
            ? (string as NSString).substring(with: NSRange(location: selection.location - 1, length: 1)) : "\n"
        if before != "\n" { insertion.append(NSAttributedString(string: "\n", attributes: NotesEditor.base)) }
        insertion.append(attachment(image, path: path))
        insertion.append(NSAttributedString(string: "\n", attributes: NotesEditor.base))
        if shouldChangeText(in: selection, replacementString: insertion.string) {
            textStorage?.replaceCharacters(in: selection, with: insertion)
            didChangeText()
            setSelectedRange(NSRange(location: selection.location + insertion.length, length: 0))
        }
    }

    @discardableResult
    func appendAtEnd(_ text: String) -> Bool {
        guard let storage = textStorage, !text.isEmpty else { return false }
        let end = NSRange(location: storage.length, length: 0)
        let cursor = selectedRanges
        guard shouldChangeText(in: end, replacementString: text) else { return false }
        storage.replaceCharacters(in: end, with: NSAttributedString(string: text, attributes: NotesEditor.base))
        didChangeText()
        selectedRanges = cursor
        scrollRangeToVisible(NSRange(location: storage.length, length: 0))
        return true
    }

    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        let content = string as NSString
        if index <= content.length {
            let line = content.lineRange(for: NSRange(location: min(index, max(0, content.length - 1)), length: 0))
            let text = content.substring(with: line)
            for (marker, other) in [("- [ ] ", "- [x] "), ("- [x] ", "- [ ] ")] where text.hasPrefix(marker) {
                let box = NSRange(location: line.location + 2, length: 3)
                if index >= box.location && index <= box.location + box.length {
                    let markerRange = NSRange(location: line.location, length: marker.count)
                    if shouldChangeText(in: markerRange, replacementString: other) {
                        textStorage?.replaceCharacters(in: markerRange, with: other)
                        didChangeText()
                    }
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    override func didChangeText() {
        super.didChangeText()
        restyle()
        onChange?(markdown())
        needsDisplay = true
    }

    func restyle() {
        guard let storage = textStorage, !restyling else { return }
        restyling = true
        defer { restyling = false }
        NotesEditor.style(storage)
        typingAttributes = NotesEditor.base
    }
}
