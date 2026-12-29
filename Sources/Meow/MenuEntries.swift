import Foundation

/// The items both of Meow's menus open and close with (the menu bar icon's and the round widget's right-click
/// menu), in the same words and order (spec §3.6). The two menus are drawn differently (an `NSMenu` and a SwiftUI
/// context menu), so each draws these, and `MenuShots` draws them for the pictures.
struct MenuEntry: Equatable {
    enum Action: Equatable {
        case openList, nextNeedsYou, toggleWidget, setUp, update, quit
    }

    /// The shortcut's modifiers.
    enum Modifiers: Equatable {
        case none, controlOption, command
    }

    let title: String
    let symbol: String
    let action: Action
    var key = ""
    var modifiers = Modifiers.none
    var enabled = true

    /// The shortcut as a menu shows it ("⌃⌥J", "⌘Q"), or "".
    var shortcut: String {
        guard !key.isEmpty else { return "" }
        switch modifiers {
        case .none: return key.uppercased()
        case .controlOption: return "\u{2303}\u{2325}" + key.uppercased()
        case .command: return "\u{2318}" + key.uppercased()
        }
    }
}

enum MenuEntries {
    /// The first items: open the list, go to the next session that needs you (only when one does), hide or show
    /// the widget.
    static func top(waiting: Int, widgetShown: Bool) -> [MenuEntry] {
        [
            MenuEntry(title: "Open List", symbol: "list.bullet.rectangle", action: .openList, key: "j", modifiers: .controlOption),
            MenuEntry(title: "Next Session That Needs You", symbol: "arrow.right.circle", action: .nextNeedsYou, key: "n",
                      modifiers: .controlOption, enabled: waiting > 0),
            MenuEntry(title: widgetShown ? "Hide Widget" : "Show Widget", symbol: widgetShown ? "eye.slash" : "eye",
                      action: .toggleWidget),
        ]
    }

    /// Which Meow this is, and the way to ask for a newer one.
    static func version(_ installed: Int) -> [MenuEntry] {
        [
            MenuEntry(title: "Meow, version \(installed)", symbol: "pawprint", action: .update, enabled: false),
            MenuEntry(title: "Check for New Version…", symbol: "arrow.triangle.2.circlepath", action: .update),
        ]
    }

    /// The last items: set up, quit.
    static func end() -> [MenuEntry] {
        [
            MenuEntry(title: "Set Up Meow…", symbol: "checklist", action: .setUp),
            MenuEntry(title: "Quit Meow", symbol: "power", action: .quit, key: "q", modifiers: .command),
        ]
    }
}
