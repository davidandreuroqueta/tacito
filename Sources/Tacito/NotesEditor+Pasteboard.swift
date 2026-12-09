import AppKit

extension NotesEditor {
    private static func image(of pasteboard: NSPasteboard) -> NSImage? {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: ["public.image"],
            ]) as? [URL], let url = urls.first
        {
            return NSImage(contentsOf: url)
        }
        if pasteboard.string(forType: .string) != nil { return nil }
        if pasteboard.types?.contains(where: { $0 == .png || $0 == .tiff }) == true {
            return NSImage(pasteboard: pasteboard)
        }
        return nil
    }

    override func paste(_ sender: Any?) {
        if let image = NotesEditor.image(of: .general) {
            insertImage(image)
            return
        }
        if let text = NSPasteboard.general.string(forType: .string) {
            insertText(NotesEditor.normalize(text), replacementRange: selectedRange())
        }
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if let image = NotesEditor.image(of: pboard) {
            insertImage(image)
            return true
        }
        if let text = pboard.string(forType: .string) {
            insertText(NotesEditor.normalize(text), replacementRange: selectedRange())
            return true
        }
        NSSound.beep()
        return false
    }
}
