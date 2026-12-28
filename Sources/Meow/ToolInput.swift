import Foundation

/// The few fields of a hook's `tool_input` that the live line names (Claude Code's tools, and Codex's
/// approvals). Nothing else is read: not a file's content, an edit, a prompt, a pattern or typed text.
/// Every field is read on its own and may be missing or of another shape (an MCP tool's arguments can be
/// anything): then it is simply not there, and the event still counts.
struct ToolInput: Decodable, Hashable {
    /// A shell command (Bash, PowerShell, Codex). Codex's apply_patch puts its patch here: only its
    /// "*** Update File:" lines are read.
    var command: String?
    var filePath: String?
    var notebookPath: String?
    var path: String?
    var url: String?
    /// An agent's short description (Agent, Task), or Codex's reason for a command ("network-access …").
    var description: String?
    /// The Skill tool's skill.
    var skill: String?
    /// AskUserQuestion: the first question, and how many there are.
    var firstQuestion: String?
    var questionCount = 0
    var runInBackground = false
    /// The Claude app's next-step box (its `wrap_up` tool): what was done, the question it ends a turn with, and
    /// its buttons.
    var recap: String?
    var ask: String?
    var actions: [EndQuestion.Answer] = []

    private enum Keys: String, CodingKey {
        case command, filePath, notebookPath, path, url, description, skill, questions, runInBackground, recap, ask, actions
    }

    private struct Question: Decodable { var question: String? }
    private struct Action: Decodable {
        var label: String?
        var line: String?
        /// One of the app's own buttons, which comes without words.
        var action: String?
        static let words = ["commit": "Commit", "create_pr": "Create a pull request", "merge": "Merge", "fix_ci": "Fix the checks",
                            "address_comments": "Address the comments", "resolve_conflicts": "Resolve the conflicts", "verify": "Verify it",
                            "archive": "Archive the session", "new_session": "Start a new session"]
        var answer: EndQuestion.Answer? {
            let apps = action.flatMap { Self.words[$0] }
            return (apps ?? label).map { EndQuestion.Answer(label: $0, note: line ?? "", isApps: apps != nil) }
        }
    }
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: Keys.self) else { return }
        func text(_ key: Keys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        command = text(.command)
        if command == nil, let words = (try? c.decodeIfPresent([String].self, forKey: .command)) ?? nil {
            command = words.joined(separator: " ")
        }
        filePath = text(.filePath)
        notebookPath = text(.notebookPath)
        path = text(.path)
        url = text(.url)
        description = text(.description)
        skill = text(.skill)
        let questions = ((try? c.decodeIfPresent([Lenient<Question>].self, forKey: .questions)) ?? nil) ?? []
        questionCount = questions.count
        firstQuestion = questions.first?.value?.question
        recap = text(.recap)
        ask = text(.ask)
        actions = (((try? c.decodeIfPresent([Lenient<Action>].self, forKey: .actions)) ?? nil) ?? []).compactMap { $0.value?.answer }
        runInBackground = ((try? c.decodeIfPresent(Bool.self, forKey: .runInBackground)) ?? nil) ?? false
    }
}
