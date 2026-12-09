import AppKit
import TacitoCore

@MainActor
enum ApplicationMenu {
    static func build(target: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            for item in items { menu.addItem(item) }
            holder.submenu = menu
            bar.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String, own: Bool = false) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            if own { entry.target = target }
            return entry
        }
        submenu(
            "Tácito",
            [
                item(L10n.text("Open Tácito window"), #selector(AppDelegate.showMainWindow), "0", own: true),
                .separator(),
                item(L10n.text("Hide Tácito"), #selector(NSApplication.hide(_:)), "h"),
                .separator(),
                item(L10n.text("Quit Tácito"), #selector(AppDelegate.quit), "q", own: true),
            ])
        submenu(
            L10n.text("Edit"),
            [
                item(L10n.text("Undo"), Selector(("undo:")), "z"),
                item(L10n.text("Redo"), Selector(("redo:")), "Z"),
                .separator(),
                item(L10n.text("Cut"), #selector(NSText.cut(_:)), "x"),
                item(L10n.text("Copy"), #selector(NSText.copy(_:)), "c"),
                item(L10n.text("Paste"), #selector(NSText.paste(_:)), "v"),
                item(L10n.text("Select All"), #selector(NSText.selectAll(_:)), "a"),
            ])
        submenu(
            L10n.text("Window"),
            [
                item(L10n.text("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
                item(L10n.text("Close"), #selector(NSWindow.performClose(_:)), "w"),
            ])
        return bar
    }
}
