import AppKit
import Carbon.HIToolbox

/// The keyboard: ⌃⌥J opens the list with the keyboard on it, ⌃⌥N goes to the next session that needs
/// you. Opened by the mouse, the list never takes the keyboard: your terminal keeps your keystrokes.
///
/// "The list has the keyboard" is "the list's window is key", however that came about (⌃⌥J). It
/// ends however the window stops being key: Esc, ⌃⌥J again, a click elsewhere, going to a session, the
/// list closing.
extension PanelController {
    /// Called once, when the panel is set up.
    func watchKeys() {
        let center = NotificationCenter.default
        keys.observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: listPanel, queue: .main) { [weak self] _ in
                self?.keyboardBegan()
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: listPanel, queue: .main) { [weak self] _ in
                self?.keyboardEnded()
            },
        ]
    }

    /// The rows as the list shows them right now (searched, folded).
    private var keyboardRows: [Session] { KeyRules.rows(in: store.groups, folded: store.isFolded) }

    /// The list changed: the selection follows.
    func keysFollowList() {
        keys.update(rows: keyboardRows)
    }

    // MARK: - ⌃⌥J

    /// Opens the list with the keyboard on it; pressed again, closes it and gives the keyboard back.
    /// A list that is open already (under the mouse, or Always Open) takes the keyboard and stays open.
    /// A hidden widget comes out for this one use, and goes again when the list gives the keyboard back.
    func toggleKeyboard() {
        if listPanel.isKeyWindow {
            leaveKeyboard(close: true)
            return
        }
        keepForThisUse()
        if !widgetShown {
            keys.shownForThisUse = true
            setShown(true, remember: false)
        }
        setExpanded(true)
        // Key first: from here on nothing closes the list under the hover rules (it has the keyboard).
        listPanel.makeKey()
        if !listPanel.isKeyWindow { listPanel.makeKeyAndOrderFront(nil) }
    }

    /// Ends the keyboard's turn: the keyboard goes back to the app that had it, and
    /// (`close`, unless the list is kept open) the list closes.
    func leaveKeyboard(close: Bool) {
        giveKeyboardBack()
        if close, !keepListOpen { setExpanded(false) }
    }

    /// A widget about to be hidden again (see `keyboardEnded`) stays: the keyboard is back on it.
    private func keepForThisUse() {
        guard let pending = keys.hideAgain else { return }
        pending.cancel()
        keys.hideAgain = nil
        keys.shownForThisUse = true
    }

    private func keyboardBegan() {
        keepForThisUse()
        keys.begin(rows: keyboardRows)
        guard keys.monitor == nil else { return }
        keys.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.listPanel, self.handleKey(event) else { return event }
            return nil
        }
    }

    private func keyboardEnded() {
        if let monitor = keys.monitor {
            NSEvent.removeMonitor(monitor)
            keys.monitor = nil
        }
        keys.end()
        guard keys.shownForThisUse else { return }
        // The widget was hidden before ⌃⌥J: it goes again, once the list has closed.
        keys.shownForThisUse = false
        setExpanded(false)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.keys.hideAgain = nil
            if !self.keys.shownForThisUse { self.setShown(false, remember: false) }
        }
        keys.hideAgain = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// The keys the list answers. Other plain keys do nothing (unanswered, each would beep).
    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (Int(event.keyCode), modifiers) {
        case (kVK_UpArrow, []): keys.move(.up)
        case (kVK_DownArrow, []): keys.move(.down)
        case (kVK_UpArrow, .option): keys.move(.first)
        case (kVK_DownArrow, .option): keys.move(.last)
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): goToSelected()
        case (kVK_Escape, []): giveKeyboardBack()
        case (kVK_Tab, _), (kVK_Space, _): return false
        default: return modifiers.isEmpty || modifiers == .shift
        }
        return true
    }

    /// Return: the same as a click on the selected row (it is seen now), and the list closes.
    private func goToSelected() {
        guard let id = keys.selected, let session = store.sessions.first(where: { $0.id == id }) else { return }
        leaveKeyboard(close: true)
        go(to: session)
    }

    // MARK: - ⌃⌥N

    /// Goes to the next session that needs you (longest waiting first, then round again), from anywhere,
    /// without opening the list. With none, says so quietly beside the widget.
    func nextNeedsYou() {
        guard let target = NeedsYouOrder.next(after: keys.lastNext, in: store.sessions) else {
            sayNothingNeedsYou()
            return
        }
        keys.lastNext = NeedsYouOrder.Mark(target)
        if listPanel.isKeyWindow { leaveKeyboard(close: true) }
        store.jump(to: target)
    }

    /// "Nothing needs you", beside the widget: level with the strip's mark, or beside the round button.
    /// A hidden widget has a place too: the notice stands where it would be.
    private func sayNothingNeedsYou() {
        layout()
        guard let screen = currentScreen else { return }
        let visible = screen.visibleFrame
        let onLeft: Bool, middle: CGFloat, beside: NSRect
        if style == .strip {
            onLeft = alignRight
            beside = expanded ? listRect : circleRect
            middle = listRect.maxY - Metrics.markSlot
        } else {
            onLeft = circleRect.midX > visible.midX
            beside = circleRect
            middle = circleRect.midY
        }
        let edge = onLeft ? beside.minX - Metrics.gap : beside.maxX + Metrics.gap
        quiet.show("Nothing needs you", edge: edge, middle: middle, onLeft: onLeft)
    }
}
