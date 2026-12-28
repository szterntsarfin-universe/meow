import Foundation

/// Whether a card may offer "Allow once". Yes only for calls on a short list of known, harmless ones; anything
/// else, and anything this cannot read with certainty, sends the user to Claude.
enum AskVerdict: Equatable {
    case canAllow
    case openClaude(String)

    static let deletes = AskVerdict.openClaude("This can delete or overwrite things. Open the session to look before you approve.")
    static let sends = AskVerdict.openClaude("This can send or publish something. Open the session to look before you approve.")
    static let secrets = AskVerdict.openClaude("This may read passwords or keys. Open the session to look before you approve.")
    static let unknown = AskVerdict.openClaude("Meow doesn\u{2019}t know this one. Open the session to look before you approve.")
}

enum AskRules {
    static func verdict(tool: String, input: [String: Any], cwd: String) -> AskVerdict {
        switch tool {
        case "Bash":
            guard let command = input["command"] as? String, input["dangerouslyDisableSandbox"] as? Bool != true else { return .unknown }
            return shell(command)
        case "Read", "Glob", "Grep", "LS", "NotebookRead":
            let words = input.values.compactMap { $0 as? String }
            return words.contains(where: namesSecret) ? .secrets : .canAllow
        case "WebSearch":
            return .canAllow
        case "Write", "Edit", "MultiEdit", "NotebookEdit":
            guard let path = (input["file_path"] ?? input["notebook_path"]) as? String else { return .unknown }
            return change(of: path, whole: tool == "Write", cwd: cwd)
        default:
            let name = tool.lowercased()
            if ["delete", "remove", "trash", "clear"].contains(where: name.contains) { return .deletes }
            if ["send", "create", "post", "publish", "share", "reply", "update", "forward"].contains(where: name.contains) { return .sends }
            return .unknown
        }
    }

    // MARK: Files

    /// A change inside the session's own folder, to an ordinary file. Not a hidden one (settings, hooks, git), and
    /// not one that would be replaced whole.
    private static func change(of path: String, whole: Bool, cwd: String) -> AskVerdict {
        let base = URL(fileURLWithPath: cwd).resolvingSymlinksInPath().standardizedFileURL.path
        let file = URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: cwd, isDirectory: true))
            .resolvingSymlinksInPath().standardizedFileURL.path
        guard !cwd.isEmpty, base != "/", file.hasPrefix(base + "/") else { return .unknown }
        let inside = file.dropFirst(base.count + 1).split(separator: "/")
        if inside.contains(where: { $0.hasPrefix(".") }) { return .unknown }
        if whole, FileManager.default.fileExists(atPath: file) { return .deletes }
        return .canAllow
    }

    private static let secretWords = [".env", ".ssh", ".aws", ".gnupg", ".netrc", ".pem", "id_rsa", "id_ed25519", "credential", "secret",
                                      "password", "passwd", "token", "keychain", "cookies", "private"]
    static func namesSecret(_ text: String) -> Bool {
        // (/private is only where macOS keeps its temporary files.)
        var low = text.lowercased()
        for top in ["/private/tmp/", "/private/var/"] { low = low.replacingOccurrences(of: top, with: "/") }
        return secretWords.contains(where: low.contains)
    }

    // MARK: Shell commands

    private static let deleting: Set<String> = ["rm", "rmdir", "unlink", "trash", "shred", "dd", "mkfs", "diskutil", "truncate", "mv"]
    private static let sending: Set<String> = ["curl", "wget", "ssh", "scp", "sftp", "rsync", "nc", "ftp", "mail", "sendmail", "gh", "osascript"]
    private static let reading: Set<String> = ["ls", "pwd", "cat", "head", "tail", "wc", "grep", "which", "whoami", "stat", "du", "df",
                                               "echo", "cd", "basename", "dirname", "true"]
    private static let gitReading: Set<String> = ["status", "log", "diff", "show", "rev-parse", "ls-files"]
    private static let checks: Set<String> = ["test", "lint", "build", "typecheck", "check"]
    private static let quietFlags: Set<String> = ["-v", "-q", "-x", "--verbose", "--quiet", "--run", "--watch=false"]

    static func shell(_ command: String) -> AskVerdict {
        guard let parts = split(command), !parts.isEmpty else { return guess(command) }
        for words in parts {
            let verdict = one(words)
            if verdict != .canAllow { return verdict == .unknown ? guess(command) : verdict }
        }
        return .canAllow
    }

    private static func one(_ words: [String]) -> AskVerdict {
        guard let name = words.first else { return .unknown }
        let rest = Array(words.dropFirst())
        if rest.contains(where: namesSecret) { return .secrets }
        if reading.contains(name) { return .canAllow }
        switch name {
        case "git":
            guard let verb = rest.first, gitReading.contains(verb),
                  !rest.contains(where: { $0.hasPrefix("--output") || $0.hasPrefix("--ext") || $0.hasPrefix("--textconv") }) else { return .unknown }
            return .canAllow
        case "npm", "pnpm", "yarn", "bun":
            let task = rest.first == "run" ? Array(rest.dropFirst()) : rest
            guard let first = task.first, checks.contains(first) else { return .unknown }
            return plain(task.dropFirst())
        case "swift", "cargo", "go":
            guard let verb = rest.first, ["build", "test", "check", "vet"].contains(verb) else { return .unknown }
            return plain(rest.dropFirst())
        case "pytest":
            return plain(rest[...])
        case "mkdir":
            let names = rest.filter { $0 != "-p" }
            return !names.isEmpty && names.allSatisfy { !$0.hasPrefix("-") && !$0.hasPrefix("/") && !$0.hasPrefix("~") && !$0.contains("..") }
                ? .canAllow : .unknown
        default:
            return .unknown
        }
    }

    /// Names of tests and folders, and a few harmless switches: no other option (some run programs or write files).
    private static func plain(_ words: ArraySlice<String>) -> AskVerdict {
        words.allSatisfy { !$0.hasPrefix("-") || quietFlags.contains($0) } ? .canAllow : .unknown
    }

    /// The commands in a line joined by `&&`, `||`, `;` and `|`, each as its words. Nil when there is anything else
    /// the shell would act on (a variable, a substitution, a redirection, a second line, the background).
    static func split(_ command: String) -> [[String]]? {
        var parts: [[String]] = [[]], word = "", started = false
        var quote: Character?
        let chars = Array(command.trimmingCharacters(in: .whitespaces))
        func plainText(_ c: Character) -> Bool {
            c.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && $0.properties.generalCategory != .format
                && $0.properties.generalCategory != .lineSeparator && $0.properties.generalCategory != .paragraphSeparator }
        }
        func endWord() {
            if started { parts[parts.count - 1].append(word) }
            word = ""
            started = false
        }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            guard plainText(c), c != "\\", c != "`", c != "!" else { return nil }
            if let open = quote {
                if c == open { quote = nil } else if open == "\"", c == "$" { return nil } else { word.append(c) }
            } else if c == "'" || c == "\"" {
                quote = c
                started = true
            } else if c == " " {
                endWord()
            } else if c == ";" || c == "|" || c == "&" {
                let double = i + 1 < chars.count && chars[i + 1] == c
                if c == "&", !double { return nil }
                if c == ";", double { return nil }
                if double { i += 1 }
                endWord()
                if parts[parts.count - 1].isEmpty { return nil }
                parts.append([])
            } else if "$<>(){}#=".contains(c), c != "=" || parts[parts.count - 1].isEmpty {
                return nil
            } else {
                word.append(c)
                started = true
            }
            i += 1
        }
        guard quote == nil else { return nil }
        endWord()
        if parts.last?.isEmpty == true {
            guard chars.last == ";" else { return nil }
            parts.removeLast()
        }
        return parts
    }

    /// The nearest reason to give for a command that is not offered. (Only words for the user: it allows nothing.)
    private static func guess(_ command: String) -> AskVerdict {
        let words = Set(command.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "_" }.map(String.init))
        if !words.isDisjoint(with: deleting) || !words.isDisjoint(with: ["-delete", "clean", "reset", "drop"]) { return .deletes }
        if !words.isDisjoint(with: sending) || !words.isDisjoint(with: ["push", "publish", "deploy"]) { return .sends }
        return namesSecret(command) ? .secrets : .unknown
    }
}
