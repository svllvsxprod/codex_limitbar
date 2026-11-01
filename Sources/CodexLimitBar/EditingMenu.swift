import AppKit

/// Accessory apps still need an Edit menu for standard text key equivalents.
/// Nil targets route actions to the current field editor or WebKit responder.
@MainActor
enum EditingMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        let application = NSMenuItem()
        application.submenu = NSMenu(title: L10n.text("app_name"))
        main.addItem(application)
        let item = NSMenuItem()
        let edit = NSMenu(title: L10n.text("edit_menu"))
        item.submenu = edit
        main.addItem(item)
        let commands: [(String, String, String, NSEvent.ModifierFlags)] = [
            ("edit_undo", "undo:", "z", .command),
            ("edit_redo", "redo:", "z", [.command, .shift]),
            ("edit_cut", "cut:", "x", .command),
            ("edit_copy", "copy:", "c", .command),
            ("edit_paste", "paste:", "v", .command),
            ("edit_select_all", "selectAll:", "a", .command)
        ]
        for (title, action, key, modifiers) in commands {
            if action == "cut:" { edit.addItem(.separator()) }
            let command = NSMenuItem(title: L10n.text(title), action: NSSelectorFromString(action), keyEquivalent: key)
            command.keyEquivalentModifierMask = modifiers
            edit.addItem(command)
        }
        return main
    }
}
