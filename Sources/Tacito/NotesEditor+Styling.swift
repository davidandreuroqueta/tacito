import AppKit

extension NotesEditor {
    private static let source = NSFont.systemFont(ofSize: 13.5)

    private static var baseParagraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = margin
        style.headIndent = margin
        style.paragraphSpacing = 3
        style.lineSpacing = 1.5
        return style
    }
    static var base: [NSAttributedString.Key: Any] {
        [.font: source, .foregroundColor: NSColor.labelColor, .paragraphStyle: baseParagraph]
    }

    static func style(_ storage: NSTextStorage) {
        let content = storage.string as NSString
        storage.beginEditing()
        let whole = NSRange(location: 0, length: content.length)
        storage.removeAttribute(.strikethroughStyle, range: whole)
        storage.addAttributes(
            [
                .font: NotesEditor.source, .foregroundColor: NSColor.labelColor,
                .paragraphStyle: NotesEditor.baseParagraph,
            ], range: whole)
        var location = 0
        while location < content.length {
            let line = content.lineRange(for: NSRange(location: location, length: 0))
            let text = content.substring(with: line)
            styleLine(text, range: line, in: storage)
            location = line.location + max(1, line.length)
        }
        styleBold(storage, in: whole)
        storage.endEditing()
    }

    private static func styleBold(_ storage: NSTextStorage, in whole: NSRange) {
        let bold = try! NSRegularExpression(pattern: #"\*\*([^*\n]+)\*\*"#)
        for match in bold.matches(in: storage.string, range: whole) {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 13.5, weight: .semibold), range: match.range)
            for marker in [
                NSRange(location: match.range.location, length: 2),
                NSRange(location: NSMaxRange(match.range) - 2, length: 2),
            ] {
                storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: marker)
            }
        }
    }

    private static func styleLine(_ text: String, range: NSRange, in storage: NSTextStorage) {
        func prefixRange(_ length: Int) -> NSRange {
            NSRange(location: range.location, length: min(length, range.length))
        }
        func indent(_ extra: CGFloat) {
            let style = NotesEditor.baseParagraph.mutableCopy() as! NSMutableParagraphStyle
            style.headIndent = NotesEditor.margin + extra
            storage.addAttribute(.paragraphStyle, value: style, range: range)
        }
        if styleHeading(text, range: range, in: storage) { return }
        if text.hasPrefix("- [x] ") || text.hasPrefix("- [X] ") {
            indent(30)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: prefixRange(6))
            let rest = NSRange(location: range.location + 6, length: max(0, range.length - 6))
            storage.addAttributes(
                [
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .foregroundColor: NSColor.secondaryLabelColor,
                ], range: rest)
        } else if text.hasPrefix("- [ ] ") {
            indent(30)
            storage.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: prefixRange(5))
        } else if text.hasPrefix("- ") || text.hasPrefix("* ") {
            indent(12)
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: prefixRange(1))
        } else if text.hasPrefix(">") {
            let style = NotesEditor.baseParagraph.mutableCopy() as! NSMutableParagraphStyle
            style.firstLineHeadIndent = NotesEditor.margin + 9
            style.headIndent = NotesEditor.margin + 9
            style.paragraphSpacing = 0
            storage.addAttribute(.paragraphStyle, value: style, range: range)
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: prefixRange(1))
        }
    }

    private static func styleHeading(_ text: String, range: NSRange, in storage: NSTextStorage) -> Bool {
        let levels: [(String, CGFloat, NSFont.Weight)] = [
            ("### ", 14, .semibold), ("## ", 15.5, .semibold), ("# ", 18, .bold),
        ]
        for (marker, size, weight) in levels where text.hasPrefix(marker) {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: size, weight: weight), range: range)
            let markerRange = NSRange(location: range.location, length: min(marker.count, range.length))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: markerRange)
            let style = NotesEditor.baseParagraph.mutableCopy() as! NSMutableParagraphStyle
            style.paragraphSpacingBefore = 6
            storage.addAttribute(.paragraphStyle, value: style, range: range)
            return true
        }
        return false
    }
}
