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

    /// The one place of `answer` (a button, or the first words of a row: answers with a note come as rows), or nil
    /// unless the question is there with every one of its answers after it.
    static func button(for answer: EndQuestion.Answer, of q: EndQuestion, in nodes: [Node]) -> Int? {
        guard q.answers.contains(answer), !answer.isApps, let start = end(of: q.text, in: nodes) else { return nil }
        let after = nodes.indices.filter { $0 > start && $0 <= start + 60 }
        var found: Int?
        for one in q.answers where !one.isApps {
            let same = after.filter { nodes[$0].button ? matches(nodes[$0].text, one) : startsRow(at: $0, of: one, in: nodes) }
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
        let label = plain(answer.label)
        guard !label.isEmpty, rest.hasPrefix(label) else { return false }
        rest.removeFirst(label.count)
        rest = words(rest)
        let note = words(answer.note)
        if !note.isEmpty, rest.hasPrefix(note) { rest.removeFirst(note.count) }
        // (What may be left is the button's key: ⌘ and Return, as signs or words.)
        for key in ["command", "cmd", "enter", "return"] { rest = rest.replacingOccurrences(of: key, with: "", options: .caseInsensitive) }
        return !rest.contains { $0.isLetter || $0.isNumber }
    }

    /// A row reads: its letter, the label, perhaps "Recommended", the note.
    private static func startsRow(at i: Int, of answer: EndQuestion.Answer, in nodes: [Node]) -> Bool {
        guard !answer.note.isEmpty, !answer.label.isEmpty, plain(nodes[i].text) == plain(answer.label) else { return false }
        return nodes[(i + 1)...].prefix(3).contains { !$0.button && words($0.text) == words(answer.note) }
    }

    /// (The app drops the full stop at the end of its texts.)
    private static func plain(_ text: String) -> String {
        var text = text.filter { !$0.isWhitespace && $0 != "`" && $0 != "*" }
        if text.hasSuffix("."), !text.hasSuffix("..") { text.removeLast() }
        return text
    }

    /// A note's letters and digits: its signs may be drawn otherwise.
    private static func words(_ text: String) -> String { text.filter { $0.isLetter || $0.isNumber } }

    // MARK: Pressing it

    private static let queue = DispatchQueue(label: "Meow.OneTap", qos: .userInitiated)

    /// `open` brings the session forward. `goesOn` says, right before the press, whether it still waits. `failed`:
    /// nothing was pressed, or nothing came of it.
    static func press(_ answer: EndQuestion.Answer, of q: EndQuestion, session id: String, open: () -> Void,
                      goesOn: @escaping () -> Bool, failed: @escaping () -> Void) {
        let before = NSWorkspace.shared.frontmostApplication
        open()
        guard allowed else { return }
        queue.async {
            var why = "no window of this session"
            var misses = 0
            let end = Date().addingTimeInterval(8)
            // (Once the question is there and its answers still don't fit, waiting longer won't help.)
            while Date() < end, misses < 6 {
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
                            if OneTap.end(of: q.text, in: read.map(\.node)) != nil { misses += 1 }
                            continue
                        }
                        let ways = read[i].node.button ? [read[i].element] : rows(around: read[i].element, answer, of: q)
                        for way in ways {
                            guard DispatchQueue.main.sync(execute: goesOn) else { return note("it no longer waits") }
                            // (The page may have moved on while it was read.)
                            guard address(page).contains(id) else { return note("the window moved on") }
                            let result = AXUIElementPerformAction(way, kAXPressAction as CFString)
                            note("pressed \(value(way, kAXRoleAttribute) as? String ?? "?"): \(result == .success)")
                            // It took it when the session works again, or the box is gone. Only else the row's next part.
                            for _ in 0..<8 {
                                Thread.sleep(forTimeInterval: 0.25)
                                if !DispatchQueue.main.sync(execute: goesOn) || button(for: answer, of: q, in: nodes(in: page).map(\.node)) == nil {
                                    return giveBack(to: before, from: app)
                                }
                            }
                        }
                        note("nothing came of it, ways: \(ways.count)")
                        return DispatchQueue.main.async(execute: failed)
                    }
                }
            }
            note(why)
            DispatchQueue.main.async(execute: failed)
        }
    }

    /// The parts of the answer's row that can be pressed, controls first: around its label, and holding neither the
    /// question nor another answer.
    private static func rows(around label: AXUIElement, _ answer: EndQuestion.Answer, of q: EndQuestion) -> [AXUIElement] {
        let others = [plain(q.text)] + q.answers.filter { $0 != answer }.map { plain($0.label) }
        let controls = [kAXButtonRole, kAXRadioButtonRole, kAXCheckBoxRole, kAXMenuItemRole, "AXLink"]
        var found: [(el: AXUIElement, control: Bool)] = [], el = label, line: [String] = []
        for _ in 0..<8 {
            guard let up = value(el, kAXParentAttribute), CFGetTypeID(up) == AXUIElementGetTypeID() else { break }
            // (A CF type, checked by its type id above.) swiftlint:disable:next force_cast
            el = up as! AXUIElement
            guard !texts(in: el).contains(where: { others.contains(plain($0)) }) else { break }
            var names: CFArray?
            AXUIElementCopyActionNames(el, &names)
            let role = value(el, kAXRoleAttribute) as? String ?? "?"
            let presses = (names as? [String] ?? []).contains(kAXPressAction as String)
            line.append(role + (presses ? "+" : ""))
            if presses { found.append((el, controls.contains(role))) }
        }
        note("row: " + line.joined(separator: " < "))
        return found.filter(\.control).map(\.el) + found.filter { !$0.control }.map(\.el)
    }

    /// The user goes back to the app they were in, unless they have gone elsewhere meanwhile.
    private static func giveBack(to before: NSRunningApplication?, from claude: NSRunningApplication) {
        guard let before, before.processIdentifier != claude.processIdentifier, before.processIdentifier != getpid() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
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
        return texts(in: button).joined(separator: " ")
    }

    private static func texts(in el: AXUIElement) -> [String] {
        var found: [String] = [], seen = 0
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 12, seen < 300 else { return }
            seen += 1
            if value(el, kAXRoleAttribute) as? String == kAXStaticTextRole { return found.append(value(el, kAXValueAttribute) as? String ?? "") }
            children(el).forEach { walk($0, depth + 1) }
        }
        walk(el, 0)
        return found
    }

    // MARK: Finding out why

    /// What went wrong, for whoever works on Meow: kept only with `defaults write local.meow.beta oneTapLog -bool true`.
    static func note(_ text: String, once: Bool = false) {
        guard UserDefaults.standard.bool(forKey: "oneTapLog") else { return }
        if once {
            guard text != lastNote else { return }
            lastNote = text
        }
        let file = Config.dataFolder.appendingPathComponent("one-tap.log")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + "\(Date()) \(text)\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static var lastNote = ""

    private static func summary(_ nodes: [Node], _ q: EndQuestion) -> String {
        let at = end(of: q.text, in: nodes)
        let near = at.map { nodes[$0...].prefix(20) } ?? nodes.suffix(20)
        return "\(nodes.count) read, question \(at == nil ? "missing" : "found"), then "
            + near.map { ($0.button ? "[" : "") + $0.text.prefix(40) + ($0.button ? "]" : "") }.joined(separator: " | ")
    }
}
