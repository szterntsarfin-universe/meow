import Foundation

/// Adds Meow's hooks to Claude Code (and to Codex: `HookInstaller+Codex.swift`), from the app: what `install.sh` does
/// with `scripts/meow_hooks.py`, for the "Set Up Meow" window. It must write what that script writes: the same config
/// folders, entries, backup and text. The self-test runs both and compares the files.
struct HookInstaller {
    /// The events, in meow_hooks.py's order. (An older Claude Code skips one it does not know, with a warning.)
    static let events = ["SessionStart", "UserPromptSubmit", "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd",
                         "PreToolUse", "PostToolUse", "PostToolUseFailure", askEvent]
    /// The one event Meow answers: its hook waits for the card.
    static let askEvent = "PermissionRequest"
    static let needsMatcher: Set<String> = ["PreToolUse", "PostToolUse", "PostToolUseFailure", askEvent]

    /// The home folder: the user's (`Config.home`), or a made-up one in the tests.
    let home: String

    /// Where the hook scripts go: the one that tells Meow what happens, and the one that waits for an answer.
    var hookCommand: String { join(home, ".claude/hooks/meow-hook.sh") }
    var askCommand: String { join(home, ".claude/hooks/meow-ask.sh") }
    func command(for event: String) -> String { event == Self.askEvent ? askCommand : hookCommand }

    /// Meow's record of the Claude Code config folders it has seen in use (`Profiles`).
    var profilesFile: String { join(home, "Library/Application Support/Meow/profiles.json") }

    // MARK: - The config folders

    /// `config_folders()`: ~/.claude, every config folder Meow has seen in use (any name, anywhere), and each
    /// ~/.claude-<name> that is a config folder (it has settings or sessions). One entry per real folder.
    func configFolders() -> [String] {
        let fm = FileManager.default
        let main = join(home, ".claude")
        var candidates = [main]
        if let data = fm.contents(atPath: profilesFile),
           let list = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            for item in list {
                // (meow_hooks.py stops at the first entry that is not an object.)
                guard let entry = item as? [String: Any] else { break }
                if entry["kind"] as? String == "cli", let real = entry["real"] as? String, !real.isEmpty {
                    candidates.append(Self.normalised(real))
                }
            }
        }
        let names = ((try? fm.contentsOfDirectory(atPath: home)) ?? []).filter { $0.hasPrefix(".claude-") }.sorted()
        candidates += names.map { join(home, $0) }

        var found: [String] = []
        var seen = Set<String>()
        for folder in candidates {
            let real = Self.resolved(folder)
            if seen.contains(real) || !isDirectory(folder) || (folder as NSString).lastPathComponent.contains("backup") {
                continue
            }
            if folder == main || fm.fileExists(atPath: join(folder, "settings.json")) || isDirectory(join(folder, "projects")) {
                seen.insert(real)
                found.append(folder)
            }
        }
        return found
    }

    // MARK: - One settings file

    /// What adding the hook to one `settings.json` did.
    enum Outcome: Equatable {
        /// Entries were added for these events, and the file written (as it was before Meow: settings.json.before-meow).
        case added([String])
        /// Every event already runs the hook: nothing written.
        case alreadySetUp
        /// Not JSON Meow can add to: left as it is.
        case unreadable
    }

    /// `read()`: a missing or empty file is `{}`; one that is not valid JSON is nil.
    static func read(_ path: String) -> SettingsJSON? {
        guard let data = FileManager.default.contents(atPath: path) else {
            return FileManager.default.fileExists(atPath: path) ? nil : .object([])
        }
        // (Python's json refuses a file that starts with a byte-order mark; Swift would drop the mark.)
        guard !data.starts(with: [0xEF, 0xBB, 0xBF]), let text = String(data: data, encoding: .utf8) else { return nil }
        if text.isEmpty { return .object([]) }
        return try? SettingsJSON.parse(text)
    }

    /// `add()`: adds the hook to one settings file for every event that does not run it yet.
    func addClaudeCodeHooks(to path: String) -> Outcome {
        guard var settings = Self.read(path), case .object = settings else { return .unreadable }
        var hooks = settings["hooks"] ?? .object([])
        guard case .object = hooks else { return .unreadable }
        var added: [String] = []
        for event in Self.events {
            let groups = hooks[event] ?? .array([])
            guard case var .array(list) = groups, let runs = Self.runs(command(for: event), in: list) else { return .unreadable }
            if runs {
                hooks.set(event, groups)
                continue
            }
            var group = SettingsJSON.object([
                ("hooks", .array([.object([("type", .string("command")), ("command", .string(command(for: event))),
                                           ("timeout", .number(event == Self.askEvent ? "86400" : "5"))])]))
            ])
            if Self.needsMatcher.contains(event) { group.set("matcher", .string("*")) }
            list.append(group)
            hooks.set(event, .array(list))
            added.append(event)
        }
        guard !added.isEmpty else { return .alreadySetUp }
        settings.set("hooks", hooks)
        do {
            try write(settings, to: path)
        } catch {
            return .unreadable
        }
        return .added(added)
    }

    /// `remove()`: takes the hook out of one settings file again. Whether the file changed.
    @discardableResult
    func removeClaudeCodeHooks(from path: String) -> Bool {
        let told = removeHooks(running: hookCommand, from: path), asked = removeHooks(running: askCommand, from: path)
        return told || asked
    }

    /// `remove()`: takes every entry that runs `command` out of one hooks file (Claude Code's settings.json or
    /// Codex's hooks.json), and any group or event left empty. Whether the file changed.
    func removeHooks(running command: String, from path: String) -> Bool {
        guard var settings = Self.read(path), case .object = settings, case var .object(events)? = settings["hooks"] else {
            return false
        }
        var changed = false
        var kept: [(key: String, value: SettingsJSON)] = []
        for (event, value) in events {
            guard case let .array(groups) = value else { return false }
            var left: [SettingsJSON] = []
            for var group in groups {
                guard case .object = group else { return false }
                guard case let .array(entries) = group["hooks"] ?? .array([]) else { return false }
                let others = entries.filter { entry in
                    if case .string(command)? = entry["command"] { return false }
                    return true
                }
                changed = changed || others.count != entries.count
                group.set("hooks", .array(others))
                if !others.isEmpty { left.append(group) }
            }
            if !left.isEmpty { kept.append((event, .array(left))) }
        }
        events = kept
        if events.isEmpty { settings.remove("hooks") } else { settings.set("hooks", .object(events)) }
        guard changed else { return false }
        try? write(settings, to: path)
        return true
    }

    /// Whether the hook runs for one event: any entry of any group runs `command`. Nil if the groups are not
    /// laid out as Claude Code lays them out.
    static func runs(_ command: String, in groups: [SettingsJSON]) -> Bool? {
        var found = false
        for group in groups {
            guard case .object = group, case let .array(entries) = group["hooks"] ?? .array([]) else { return nil }
            for entry in entries {
                guard case .object = entry else { return nil }
                if case .string(command)? = entry["command"] { found = true }
            }
        }
        return found
    }

    /// Writes a settings file as meow_hooks.py does: its folder made if need be, a copy of the file as it was before
    /// Meow kept beside it (.before-meow), then the file itself written over (in place, so a link stays a link).
    func write(_ settings: SettingsJSON, to path: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: path), let old = fm.contents(atPath: path) {
            let backup = path + ".before-meow"
            if !fm.fileExists(atPath: backup) {
                try old.write(to: URL(fileURLWithPath: backup))
                // (shutil.copy copies the permissions too.)
                if let mode = try? fm.attributesOfItem(atPath: path)[.posixPermissions] {
                    try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: backup)
                }
            }
        }
        guard let data = (settings.pythonText() + "\n").data(using: .utf8) else { return }
        try data.write(to: URL(fileURLWithPath: path))
    }

    // MARK: - Where things stand

    /// How one config folder stands.
    enum FolderState: Equatable {
        /// `outdated`: it runs some of the hooks, not all (an Update adds the rest).
        case added, missing, outdated, unreadable
    }

    /// Each config folder and whether its settings run the hooks for every event. The scripts must be in place too.
    func status() -> [(folder: String, state: FolderState)] {
        let fm = FileManager.default
        let scripts = fm.isExecutableFile(atPath: hookCommand) && fm.isExecutableFile(atPath: askCommand)
        return configFolders().map { folder in
            guard let settings = Self.read(join(folder, "settings.json")), case .object = settings else { return (folder, .unreadable) }
            let hooks = settings["hooks"] ?? .object([])
            var there = 0
            for event in Self.events {
                guard case let .array(groups) = hooks[event] ?? .array([]),
                      let runs = Self.runs(command(for: event), in: groups) else { return (folder, .unreadable) }
                there += runs ? 1 : 0
            }
            guard scripts, there > 0 else { return (folder, .missing) }
            return (folder, there == Self.events.count ? .added : .outdated)
        }
    }

    // MARK: - Installing

    /// What installing did, folder by folder.
    struct Report: Equatable {
        var folders: [String] = []
        var outcomes: [String: Outcome] = [:]
        /// The hook script could not be put in place (not in this copy of Meow, or not writable).
        var scriptMissing = false
    }

    /// What `install.sh` does for Claude Code: puts the hook scripts (from `scripts`, the app's Resources) in
    /// ~/.claude/hooks and adds the hooks to every config folder's settings.
    func installClaudeCode(scripts: URL?) -> Report {
        var report = Report()
        let fm = FileManager.default
        for target in [hookCommand, askCommand] {
            try? fm.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            let name = (target as NSString).lastPathComponent
            if let scripts, let data = fm.contents(atPath: scripts.appendingPathComponent(name).path) {
                do {
                    try data.write(to: URL(fileURLWithPath: target))
                    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target)
                } catch {
                    report.scriptMissing = true
                }
            } else if !fm.isExecutableFile(atPath: target) {
                report.scriptMissing = true
            }
        }
        // (Without its script a hook would fail each time: then nothing is added.)
        guard !report.scriptMissing else { return report }
        for folder in configFolders() {
            report.folders.append(folder)
            report.outcomes[folder] = addClaudeCodeHooks(to: join(folder, "settings.json"))
        }
        return report
    }

    // MARK: - Claude Code itself

    /// Where Claude Code's `claude` command usually is. An app started from the Finder gets a short PATH that
    /// has none of these, so they are looked in by name.
    func claudeCandidates(path: String?) -> [String] {
        let fromPath = (path ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map { join(String($0), "claude") }
        return fromPath + [
            join(home, ".local/bin/claude"), join(home, ".claude/local/claude"), "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude", join(home, ".npm-global/bin/claude"), join(home, ".bun/bin/claude"),
            join(home, ".volta/bin/claude"),
        ]
    }

    /// The `claude` command, if there is one.
    func claudeCommand(path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        claudeCandidates(path: path).first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: - Paths

    func join(_ a: String, _ b: String) -> String { (a as NSString).appendingPathComponent(b) }

    func isDirectory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    /// A path as Python's `Path()` writes it: no trailing slash, no doubled ones.
    private static func normalised(_ path: String) -> String {
        var p = path
        while p.contains("//") { p = p.replacingOccurrences(of: "//", with: "/") }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// `Path.resolve()`: links followed (and /private kept, unlike `URL.resolvingSymlinksInPath`).
    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }
}
