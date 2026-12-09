import AppKit

extension NotesEditor {
    private static var timeAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager else { return }
        let paragraphTimes = times()
        let content = string as NSString
        var location = 0
        var lineIndex = 0
        while location < content.length && lineIndex < paragraphTimes.count {
            let line = content.lineRange(for: NSRange(location: location, length: 0))
            let text = content.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix(">") { drawQuoteRule(line, layoutManager: layoutManager, in: rect) }
            let time = paragraphTimes[lineIndex]
            if time >= 0 && !text.isEmpty { drawTime(time, line: line, layoutManager: layoutManager, in: rect) }
            location = line.location + max(1, line.length)
            lineIndex += 1
        }
    }

    private func drawQuoteRule(_ line: NSRange, layoutManager: NSLayoutManager, in rect: NSRect) {
        let origin = textContainerOrigin
        let glyphs = layoutManager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
        var lineRect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer!)
        lineRect.origin.y += origin.y
        let bar = NSRect(x: origin.x + NotesEditor.margin, y: lineRect.minY, width: 2.5, height: lineRect.height)
        if bar.intersects(rect) {
            Brand.pink.setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
        }
    }

    private func drawTime(_ time: Double, line: NSRange, layoutManager: NSLayoutManager, in rect: NSRect) {
        let origin = textContainerOrigin
        let glyphs = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: line.location, length: 1), actualCharacterRange: nil)
        var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        lineRect.origin.y += origin.y
        guard lineRect.intersects(rect) else { return }
        let baseline = layoutManager.location(forGlyphAt: glyphs.location).y
        let label = timeFormat(time) as NSString
        let size = label.size(withAttributes: NotesEditor.timeAttributes)
        label.draw(
            at: NSPoint(
                x: origin.x + NotesEditor.margin - size.width - 8,
                y: lineRect.minY + baseline - size.height + 2), withAttributes: NotesEditor.timeAttributes)
    }
}
