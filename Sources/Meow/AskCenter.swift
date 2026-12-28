import Foundation

/// One question of Claude's AskUserQuestion tool.
struct AskQuestion: Equatable {
    struct Option: Equatable { let label: String, note: String }
    let text: String
    let options: [Option]
    let multiple: Bool
}

/// Something Claude Code waits on, held open by its hook until the user answers here or in Claude.
struct PendingAsk: Identifiable, Equatable {
    enum Kind: Equatable {
        /// What it wants to do in Claude's words (when it gave any), the exact call, and whether Allow is offered.
        case permission(title: String, byClaude: Bool, detail: String, verdict: AskVerdict)
        case questions([AskQuestion])
        /// Waits for something Meow cannot answer (a chat, Cowork, Codex, a plan): it only opens the session.
        /// `inClaude`: a question Claude ended its turn with.
        case elsewhere(EndQuestion, inClaude: Bool)
        /// A finished session: the last thing it wrote, or nil when Meow cannot see it.
        case last(String?)
    }
    let id: UUID
    let sessionID: String
    let kind: Kind
    /// The last thing Claude wrote before it, or "".
    let said: String
    /// The tool's input exactly as it came (the answer to a question must send it back).
    let input: Data
    let tool: String
    /// Which subagent asks, or "" for the session itself.
    var agent = ""
    /// The process that waits for the answer (Claude Code), when known.
    var parent: pid_t = 0
    let at = Date()
}

/// The asks waiting for an answer, oldest first, and the answers given to them.
final class AskCenter: ObservableObject {
    @Published private(set) var asks: [PendingAsk] = []
    /// The session whose card is open. A card opens only when the user clicks its cat.
    @Published private(set) var shown: String?
    /// The card that only opens its session, for one that waits for something Meow cannot answer.
    private var opener: PendingAsk?
    var card: PendingAsk? { shown.flatMap { id in asks.first { $0.sessionID == id } ?? opener } }
    /// Sends the hook its answer; empty data lets it go without one, and Claude goes on asking by itself.
    var reply: (UUID, Data) -> Void = { _, _ in }

    /// The user answered this session's ask here.
    var onAnswered: (String) -> Void = { _ in }

    func waits(_ session: String) -> Bool { asks.contains { $0.sessionID == session } }

    /// The user clicked a session that waits: its card opens. (A click on the same one again closes it.)
    func show(_ s: Session, _ question: EndQuestion? = nil) {
        guard shown != s.id else { return close() }
        let kind = PendingAsk.Kind.elsewhere(question ?? EndQuestion(text: s.liveLine?.text ?? "Needs your answer"), inClaude: question != nil)
        opener = waits(s.id) ? nil : PendingAsk(id: UUID(), sessionID: s.id, kind: kind, said: "", input: Data(), tool: "")
        shown = s.id
    }

    /// The user clicked a finished session: its last message.
    func showLast(_ s: Session, _ text: String?) {
        opener = PendingAsk(id: UUID(), sessionID: s.id, kind: .last(text), said: "", input: Data(), tool: "")
        shown = s.id
    }

    /// The card goes; what it asked still waits, here and in Claude.
    func close() {
        opener = nil
        if shown != nil { shown = nil }
    }

    /// The sessions changed: the open card goes with a session that no longer waits (or, finished, that works again).
    func follow(_ sessions: [Session]) {
        guard let shown, !waits(shown) else { return }
        var wanted = SessionStatus.waiting
        if case .last = opener?.kind { wanted = .done }
        guard sessions.first(where: { $0.id == shown })?.status != wanted else { return }
        close()
    }

    /// Takes an ask from the hook. False when it is not one a card can answer.
    func take(_ id: UUID, body: Data, headers: [String: String]) -> Bool {
        // (A scripted run has nobody sitting at it.)
        guard !(headers["x-entrypoint"] ?? "").lowercased().hasPrefix("sdk"), var ask = Self.parse(id, body) else { return false }
        ask.parent = headers["x-hook-parent"].flatMap { pid_t($0) } ?? 0
        asks.append(ask)
        watchParents()
        return true
    }

    /// What a session does next tells that its ask was answered in Claude. (Claude Code does not tell its hook.)
    func heard(_ body: Data) {
        guard !asks.isEmpty, let p = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let session = p["session_id"] as? String, let event = p["hook_event_name"] as? String else { return }
        let agent = p["agent_id"] as? String ?? ""
        for ask in asks where ask.sessionID == session {
            switch event {
            case "Stop", "StopFailure", "Interrupt", "UserPromptSubmit", "SessionEnd":
                release(ask)
            case "PostToolUse", "PostToolUseFailure":
                guard p["tool_name"] as? String == ask.tool, let input = p["tool_input"] as? NSDictionary else { continue }
                // (An answered question comes back with its answers.)
                let asked = (try? JSONSerialization.jsonObject(with: ask.input)) as? NSDictionary
                if ask.tool == "AskUserQuestion" ? input["questions"] as? NSArray == asked?["questions"] as? NSArray : input == asked { release(ask) }
            case "PreToolUse":
                // Its next step: it was told no. (Calls made together with this one come within a moment of it.)
                if agent == ask.agent, Date().timeIntervalSince(ask.at) > 2 { release(ask) }
            default:
                break
            }
        }
    }

    /// While something waits: is the Claude that asked still there? (One that was killed says nothing.)
    private func watchParents() {
        guard watch == nil else { return }
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self, !self.asks.isEmpty else {
                timer.invalidate()
                self?.watch = nil
                return
            }
            for ask in self.asks where ask.parent > 1 && kill(ask.parent, 0) != 0 && errno == ESRCH { self.release(ask) }
        }
    }
    private var watch: Timer?

    /// Its hook has gone: it was answered in Claude, stopped, or closed.
    func gone(_ id: UUID) {
        guard let ask = asks.first(where: { $0.id == id }) else { return }
        asks.removeAll { $0.id == id }
        if shown == ask.sessionID, !waits(ask.sessionID) { close() }
    }

    func release(_ ask: PendingAsk) { finish(ask, nil) }
    func deny(_ ask: PendingAsk) { finish(ask, ["behavior": "deny", "message": "The user pressed Deny in Meow."]) }

    func allow(_ ask: PendingAsk) {
        guard case .permission(_, _, _, .canAllow) = ask.kind else { return }
        finish(ask, ["behavior": "allow"])
    }

    /// `answers`: each question's text and what the user chose.
    func answer(_ ask: PendingAsk, _ answers: [String: String]) {
        guard case .questions = ask.kind, var input = (try? JSONSerialization.jsonObject(with: ask.input)) as? [String: Any] else { return }
        input["answers"] = answers
        finish(ask, ["behavior": "allow", "updatedInput": input])
    }

    private func finish(_ ask: PendingAsk, _ decision: [String: Any]?) {
        guard asks.contains(where: { $0.id == ask.id }) else { return }
        gone(ask.id)
        guard let decision else { return reply(ask.id, Data()) }
        let output = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as [String: Any]]
        reply(ask.id, (try? JSONSerialization.data(withJSONObject: output)) ?? Data())
        if !waits(ask.sessionID) { onAnswered(ask.sessionID) }
    }

    // MARK: Reading an ask

    static func parse(_ id: UUID, _ body: Data) -> PendingAsk? {
        guard let p = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              p["hook_event_name"] as? String == "PermissionRequest",
              let session = p["session_id"] as? String, let tool = p["tool_name"] as? String,
              let input = p["tool_input"] as? [String: Any],
              let raw = try? JSONSerialization.data(withJSONObject: input) else { return nil }
        let kind: PendingAsk.Kind
        switch tool {
        case "ExitPlanMode": return nil // (a plan is read in Claude)
        case "AskUserQuestion":
            guard let questions = questions(in: input) else { return nil }
            kind = .questions(questions)
        default:
            let own = (input["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let byClaude = tool == "Bash" && !own.isEmpty
            kind = .permission(title: byClaude ? own : title(of: tool), byClaude: byClaude, detail: detail(of: tool, input),
                               verdict: AskRules.verdict(tool: tool, input: input, cwd: p["cwd"] as? String ?? ""))
        }
        return PendingAsk(id: id, sessionID: session, kind: kind, said: lastWords(in: p["transcript_path"] as? String ?? ""), input: raw,
                          tool: tool, agent: p["agent_id"] as? String ?? "")
    }

    /// Claude's last words in the session's own file: read from the end of it, on this Mac, by nobody but Meow.
    static func lastWords(in path: String) -> String {
        guard let file = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: size > 262_144 ? size - 262_144 : 0)
        let text = String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
        for line in text.split(separator: "\n").reversed() {
            guard let entry = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let message = entry["message"] as? [String: Any] else { continue }
            // (What the user wrote comes after anything Claude said before it. A tool's result does not count.)
            if entry["type"] as? String == "user" {
                let parts = message["content"] as? [[String: Any]] ?? []
                if message["content"] is String || parts.contains(where: { $0["type"] as? String == "text" }) { return "" }
            }
            guard entry["type"] as? String == "assistant", entry["isSidechain"] as? Bool != true,
                  let parts = message["content"] as? [[String: Any]] else { continue }
            let words = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            if !words.isEmpty { return words.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return ""
    }

    private static func questions(in input: [String: Any]) -> [AskQuestion]? {
        guard let list = input["questions"] as? [[String: Any]], !list.isEmpty else { return nil }
        let read = list.compactMap { q -> AskQuestion? in
            guard let text = q["question"] as? String, !text.isEmpty else { return nil }
            let options = (q["options"] as? [[String: Any]] ?? []).compactMap { o in
                (o["label"] as? String).map { AskQuestion.Option(label: $0, note: o["description"] as? String ?? "") }
            }
            guard !options.isEmpty else { return nil } // (only words would answer it)
            return AskQuestion(text: text, options: options, multiple: q["multiSelect"] as? Bool ?? false)
        }
        // (Answers go by the question's text: two alike could not be told apart.)
        return read.count == list.count && Set(read.map(\.text)).count == read.count ? read : nil
    }

    private static func title(of tool: String) -> String {
        switch tool {
        case "Bash": return "Run a command"
        case "Read", "NotebookRead": return "Read a file"
        case "Glob", "Grep", "LS": return "Search your files"
        case "Write": return "Write a file"
        case "Edit", "MultiEdit", "NotebookEdit": return "Change a file"
        case "WebSearch": return "Search the web"
        case "WebFetch": return "Open a web page"
        default: return "Use \(tool.components(separatedBy: "__").last ?? tool)"
        }
    }

    /// The exact call: the whole command or path, or everything a tool was given.
    private static func detail(of tool: String, _ input: [String: Any]) -> String {
        if let path = input["file_path"] as? String {
            if tool == "Write", let text = input["content"] as? String { return "\(path)\n\n\(text)" }
            if tool == "Edit", let old = input["old_string"] as? String, let new = input["new_string"] as? String {
                return "\(path)\n\nReplace:\n\(old)\n\nWith:\n\(new)"
            }
        }
        for key in ["command", "file_path", "notebook_path", "url", "query"] {
            if let text = input[key] as? String, tool != "Grep", tool != "Glob", tool != "MultiEdit", tool != "NotebookEdit", !tool.hasPrefix("mcp__") { return text }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return tool }
        return String(decoding: data, as: UTF8.self)
    }
}
