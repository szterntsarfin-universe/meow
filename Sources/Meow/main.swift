import AppKit
import Carbon.HIToolbox

// Entry point: a Dock-less app: the floating widget, and an icon in the menu bar.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: SessionStore!
    private var panel: PanelController!
    private var server: HookServer!
    private var hotkeys: [Hotkey] = []
    private var menuBar: MenuBarItem!

    private var quitSource: DispatchSourceSignal?

    func applicationWillTerminate(_ notification: Notification) {
        store?.saveNow()
        server?.releaseAll() // (Claude goes on asking by itself)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Pointer.start()
        // Asked to stop from outside (the installer does, to put a new version in place): quit the
        // ordinary way, so the last changes are saved.
        signal(SIGTERM, SIG_IGN)
        let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quit.setEventHandler { NSApp.terminate(nil) }
        quit.resume()
        quitSource = quit

        store = SessionStore()
        panel = PanelController(store: store)
        menuBar = MenuBarItem(store: store, panel: panel)
        SetupWindow.start(store: store, panel: panel)
        Updates.start(store: store)

        // From anywhere: Control+Option+J opens the list with the keyboard on it (and closes it again);
        // Control+Option+N goes to the next session that needs you. (Not in the tests' throwaway home:
        // the shortcuts belong to the Meow the user runs.)
        if !Config.isolated {
            hotkeys = [
                Hotkey(keyCode: kVK_ANSI_J, modifiers: controlKey | optionKey) { [weak self] in self?.panel.toggleKeyboard() },
                Hotkey(keyCode: kVK_ANSI_N, modifiers: controlKey | optionKey) { [weak self] in self?.panel.nextNeedsYou() },
            ]
        }

        do {
            server = try HookServer(port: Config.port) { [weak self] body, headers in
                DispatchQueue.main.async {
                    self?.panel.asks.heard(body)
                    self?.store.handle(body: body, headers: headers)
                }
            }
            server.connect(to: panel.asks, store: store)
            server.start()
        } catch {
            NSLog("Meow: could not start the local server on port \(Config.port): \(error)")
        }
    }

    /// Opening the app again (Spotlight, Finder) brings a hidden panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }
}
