import AppKit
import ApplicationServices

/// Answers the box Claude ends a turn with (in the Claude app) from Meow's card: it opens the session and presses
/// the box's own button, through macOS Accessibility. It presses once, and only when the open window is that
/// session's and shows the very same question and answers. Else it presses nothing: the session is open to answer.
enum OneTap {
    /// One text or button of the window, in reading order.
    struct Node: Equatable {
        let button: Bool
        let text: String
    }

    static var allowed: Bool { AXIsProcessTrusted() }

    /// The session's id in the Claude app's own address; nil for one that is not a Code session of the app.
    static func appID(_ s: Session) -> String? {
        guard s.url.hasPrefix(SessionStore.desktopSessionLink) else { return nil }
        let id = String(s.url.dropFirst(SessionStore.desktopSessionLink.count))
        return id.hasPrefix("local_") && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } ? id : nil
    }

    /// Asks macOS for the switch: Meow is put in the list, and the list opens.
    static func requestPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        DesktopWatcher.openAccessibilitySettings()
    }

    // MARK: Which button

    /// The one button for `answer`, or nil unless the question is there with every one of its answers after it.
    static func button(for answer: EndQuestion.Answer, of q: EndQuestion, in nodes: [Node]) -> Int? {
        guard q.answers.contains(answer), !answer.isApps, let start = end(of: q.text, in: nodes) else { return nil }
        let after = nodes.indices.filter { $0 > start && $0 <= start + 60 && nodes[$0].button }
        var found: Int?
        for one in q.answers where !one.isApps {
            let same = after.filter { matches(nodes[$0].text, one) }
            guard same.count == 1 else { return nil }
            if one == answer { found = same[0] }
        }
        return found
    }

    /// Where the question ends: the last place it stands whole, in one text or in pieces that follow each other.
    private static func end(of question: String, in nodes: [Node]) -> Int? {
        let whole = plain(question)
        guard !whole.isEmpty else { return nil }
        for start in nodes.indices.reversed() where !nodes[start].button {
            var read = "", i = start
            while i < nodes.count, !nodes[i].button {
                read += plain(nodes[i].text)
                if read == whole { return i }
                guard whole.hasPrefix(read) else { break }
                i += 1
            }
        }
        return nil
    }

    private static func matches(_ title: String, _ answer: EndQuestion.Answer) -> Bool {
        var rest = plain(title)
        let label = plain(answer.label), note = plain(answer.note)
        guard !label.isEmpty, rest.hasPrefix(label) else { return false }
        rest.removeFirst(label.count)
        if !note.isEmpty, rest.hasPrefix(note) { rest.removeFirst(note.count) }
        // (What may be left is the button's key: ⌘ and Return, as signs or words.)
        for key in ["command", "cmd", "enter", "return"] { rest = rest.replacingOccurrences(of: key, with: "", options: .caseInsensitive) }
        return !rest.contains { $0.isLetter || $0.isNumber }
    }

    private static func plain(_ text: String) -> String { text.filter { !$0.isWhitespace && $0 != "`" && $0 != "*" } }

    // MARK: Pressing it

    private static let queue = DispatchQueue(label: "Meow.OneTap", qos: .userInitiated)

    /// `open` brings the session forward. `goesOn` says, right before the press, whether it still waits.
    static func press(_ answer: EndQuestion.Answer, of q: EndQuestion, session id: String, open: () -> Void,
                      goesOn: @escaping () -> Bool) {
        let before = NSWorkspace.shared.frontmostApplication
        open()
        guard allowed else { return }
        queue.async {
            var why = "no window of this session"
            let end = Date().addingTimeInterval(8)
            while Date() < end {
                Thread.sleep(forTimeInterval: 0.3)
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: DesktopWatcher.bundleID) {
                    let element = AXUIElementCreateApplication(app.processIdentifier)
                    AXUIElementSetMessagingTimeout(element, 1)
                    AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                    for window in value(element, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                        guard let page = page(in: window, session: id) else { continue }
                        let read = nodes(in: page)
                        guard let i = button(for: answer, of: q, in: read.map(\.node)) else {
                            why = "the box is not there: " + summary(read.map(\.node), q)
                            continue
                        }
                        guard DispatchQueue.main.sync(execute: goesOn) else { return note("it no longer waits") }
                        // (The page may have moved on while it was read.)
                        guard address(page).contains(id) else { return note("the window moved on") }
                        let result = AXUIElementPerformAction(read[i].element, kAXPressAction as CFString)
                        note("pressed: \(result == .success)")
                        if result == .success { giveBack(to: before, from: app) }
                        return // (once, whatever came of it)
                    }
                }
            }
            note(why)
        }
    }

    /// The user goes back to the app they were in, unless they have gone elsewhere meanwhile.
    private static func giveBack(to before: NSRunningApplication?, from claude: NSRunningApplication) {
        guard let before, before.processIdentifier != claude.processIdentifier, before.processIdentifier != getpid() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == claude.processIdentifier { before.activate(options: []) }
        }
    }

    // MARK: Reading the window

    private static func value(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] { value(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    private static func address(_ page: AXUIElement) -> String {
        let v = value(page, "AXURL")
        return (v as? URL)?.absoluteString ?? v as? String ?? ""
    }

    /// The window's page, when it shows this session.
    private static func page(in window: AXUIElement, session id: String) -> AXUIElement? {
        var line = [window], seen = 0
        while !line.isEmpty, seen < 400 {
            let el = line.removeFirst()
            seen += 1
            if value(el, kAXRoleAttribute) as? String == "AXWebArea", address(el).split(whereSeparator: { "/?=&#".contains($0) }).contains(Substring(id)) { return el }
            line += children(el)
        }
        return nil
    }

    /// The page's texts and buttons in reading order: its last 600 (the box is at the end, the talk can be long).
    private static func nodes(in page: AXUIElement) -> [(node: Node, element: AXUIElement)] {
        var found: [(Node, AXUIElement)] = [], seen = 0
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard seen < 5000, found.count < 600, depth < 80 else { return }
            seen += 1
            let role = value(el, kAXRoleAttribute) as? String
            if role == kAXButtonRole { return found.append((Node(button: true, text: name(of: el)), el)) }
            if role == kAXStaticTextRole { return found.append((Node(button: false, text: value(el, kAXValueAttribute) as? String ?? ""), el)) }
            for child in children(el).reversed() { walk(child, depth + 1) }
        }
        walk(page, 0)
        return found.reversed()
    }

    private static func name(of button: AXUIElement) -> String {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute] {
            if let text = value(button, key) as? String, !text.isEmpty { return text }
        }
        var texts: [String] = []
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 8 else { return }
            if value(el, kAXRoleAttribute) as? String == kAXStaticTextRole { texts.append(value(el, kAXValueAttribute) as? String ?? "") }
            children(el).forEach { walk($0, depth + 1) }
        }
        walk(button, 0)
        return texts.joined(separator: " ")
    }

    // MARK: Finding out why

    /// What went wrong, for whoever works on Meow: kept only with `defaults write local.meow.beta oneTapLog -bool true`.
    private static func note(_ text: String) {
        guard UserDefaults.standard.bool(forKey: "oneTapLog") else { return }
        let file = Config.dataFolder.appendingPathComponent("one-tap.log")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + "\(Date()) \(text)\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static func summary(_ nodes: [Node], _ q: EndQuestion) -> String {
        let at = end(of: q.text, in: nodes)
        let near = at.map { nodes[$0...].prefix(20) } ?? nodes.suffix(20)
        return "\(nodes.count) read, question \(at == nil ? "missing" : "found"), then "
            + near.map { ($0.button ? "[" : "") + $0.text.prefix(40) + ($0.button ? "]" : "") }.joined(separator: " | ")
    }
}
