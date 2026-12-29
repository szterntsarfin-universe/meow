import AppKit
import Combine

/// Meow's icon in the menu bar: how many sessions need you, and the app's few switches. It is also the
/// way back to a hidden widget.
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: SessionStore
    private let panel: PanelController
    private var watching: AnyCancellable?

    init(store: SessionStore, panel: PanelController) {
        self.store = store
        self.panel = panel
        super.init()
        item.button?.image = Self.icon()
        item.button?.imagePosition = .imageLeading
        item.button?.toolTip = "Meow"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        // On the icon: how many sessions are waiting for you (today's icon when none is). See `MenuBadge`.
        watching = store.$sessions
            .map(CatMood.waiting)
            .removeDuplicates() // (the list changes many times a minute; this number seldom does)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] waiting in
                guard let button = self?.item.button else { return }
                button.image = MenuBadge.icon(count: waiting)
                button.title = ""
                button.setAccessibilityLabel(MenuBadge.accessibilityLabel(waiting))
            }
    }

    /// The menu is put together each time it opens, so it always shows how things stand. At the top, how
    /// things stand and the two ways to keep Meow on screen, as pictures; then the switches, each with
    /// its symbol, in titled sections.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(HostedMenuItem.make(MenuHeader(store: store), height: MenuMetrics.header))
        menu.addItem(.separator())

        for entry in MenuEntries.top(waiting: store.waitingCount, widgetShown: panel.widgetShown) { add(to: menu, entry) }
        menu.addItem(.separator())

        header(menu, "Show As")
        menu.addItem(HostedMenuItem.make(MenuModePicker(controller: panel), height: MenuMetrics.modes))
        menu.addItem(.separator())

        header(menu, "The List")
        add(to: menu, "Opens on Hover", #selector(listOnHover), symbol: "cursorarrow.rays").state = panel.keepListOpen ? .off : .on
        add(to: menu, "Always Open", #selector(listAlwaysOpen), symbol: "pin").state = panel.keepListOpen ? .on : .off
        add(to: menu, "Group by Account", #selector(toggleGroups), symbol: "person.2").state = store.grouped ? .on : .off
        menu.addItem(.separator())

        header(menu, "Show Sessions")
        menu.addItem(HostedMenuItem.make(MenuReachPicker(store: store), height: MenuMetrics.reach))
        menu.addItem(.separator())

        header(menu, "Sessions")
        add(to: menu, "Clear Finished Sessions", #selector(clearFinished), symbol: "checkmark.circle")
        add(to: menu, "Remove All Sessions…", store.sessions.isEmpty ? nil : #selector(clearAll), symbol: "trash")
        add(to: menu, "Watch Claude Desktop Chats (Beta)", #selector(toggleDesktop), symbol: "macwindow")
            .state = store.watchDesktop ? .on : .off
        menu.addItem(.separator())
        if let installed = Updates.installed {
            add(to: menu, MenuEntries.version(installed, news: store.update.news?.version, heard: store.updateHeard))
            add(to: menu, "Check for New Versions", #selector(toggleUpdates), symbol: "arrow.triangle.2.circlepath")
                .state = store.checksUpdates ? .on : .off
            menu.addItem(.separator())
        }
        for entry in MenuEntries.end() { add(to: menu, entry) }
    }

    /// One of the items both menus share (`MenuEntries`).
    private func add(to menu: NSMenu, _ entry: MenuEntry) {
        let selector: Selector
        switch entry.action {
        case .openList: selector = #selector(openList)
        case .nextNeedsYou: selector = #selector(nextNeedsYou)
        case .toggleWidget: selector = #selector(toggleWidget)
        case .setUp: selector = #selector(openSetup)
        case .update: selector = #selector(update)
        case .quit: selector = #selector(quit)
        }
        let item = add(to: menu, entry.title, entry.enabled ? selector : nil, symbol: entry.symbol, key: entry.key)
        switch entry.modifiers {
        case .none, .command: break // (⌘ is a key equivalent's own)
        case .controlOption: item.keyEquivalentModifierMask = [.control, .option]
        }
    }

    /// A section's title (the system's own section header from macOS 14; before, a quiet label).
    private func header(_ menu: NSMenu, _ title: String) {
        if #available(macOS 14.0, *) {
            menu.addItem(.sectionHeader(title: title))
        } else {
            add(to: menu, title)
        }
    }

    /// Adds a menu item; one without an action is a label.
    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector? = nil, symbol: String? = nil,
                     key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        entry.isEnabled = action != nil
        if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(entry)
        return entry
    }

    @objc private func toggleWidget() { panel.toggleVisibility() }
    // (Once the menu has closed: the list takes the keyboard after it.)
    @objc private func openList() { DispatchQueue.main.async { self.panel.toggleKeyboard() } }
    @objc private func nextNeedsYou() { DispatchQueue.main.async { self.panel.nextNeedsYou() } }
    @objc private func showStrip() { panel.style = .strip }
    @objc private func showButton() { panel.style = .button }
    @objc private func listOnHover() { panel.keepListOpen = false }
    @objc private func listAlwaysOpen() { panel.keepListOpen = true }
    @objc private func toggleGroups() { store.grouped.toggle() }
    @objc private func clearFinished() { store.clearDone() }
    @objc private func clearAll() { RemoveAllSessions.confirm(store) }
    @objc private func toggleDesktop() { store.watchDesktop.toggle() }
    @objc private func toggleUpdates() { store.checksUpdates.toggle() }
    @objc private func openSetup() { SetupWindow.shared?.show() }
    @objc private func update() { DispatchQueue.main.async { Updates.shared?.offer() } }
    @objc private func quit() { NSApp.terminate(nil) }

    /// Meow's mark for the menu bar: the trefoil with one ball riding it. A template image, so macOS
    /// colours it like the other icons there (dark bar, light bar, highlighted).
    static func icon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            MenuBadge.paw()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// "Remove all sessions…": asks first, since it empties the list.
enum RemoveAllSessions {
    static func confirm(_ store: SessionStore) {
        // After the menu that asked has closed.
        DispatchQueue.main.async {
            let count = store.sessions.count
            guard count > 0 else { return }
            let alert = NSAlert()
            alert.messageText = count == 1 ? "Remove the 1 session?" : "Remove all \(count) sessions?"
            alert.informativeText = "They leave the list. A session comes back only if it gets new activity."
            alert.addButton(withTitle: "Remove")
            alert.addButton(withTitle: "Cancel")
            // Meow has no Dock icon and its panel never takes focus: bring it forward so the question shows.
            if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
            if alert.runModal() == .alertFirstButtonReturn { store.clearAll() }
        }
    }
}
