import Foundation

enum Config {
    private static let env = ProcessInfo.processInfo.environment

    /// Local port the Claude Code hook posts to. Keep in sync with scripts/meow-hook.sh.
    /// (MEOW_PORT and MEOW_HOME let the end-to-end tests run Meow beside the user's own, in a
    /// throwaway home folder: see scripts/e2e.sh.)
    static let port: UInt16 = env["MEOW_PORT"].flatMap { UInt16($0) } ?? 47824

    /// The home folder Meow looks in for Claude's folders and keeps its own list under.
    static let home: String = env["MEOW_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()

    /// Running in a throwaway home folder (`MEOW_HOME`: the end-to-end tests and CI), beside the user's own
    /// Meow: it registers no shortcuts, opens no window by itself and saves nothing to the user's settings.
    static let isolated = !(env["MEOW_HOME"] ?? "").isEmpty

    /// "Show Sessions" as an isolated run starts with it, in place of the user's setting: `MEOW_REACH=week`
    /// (a `SessionReach` name), or `MEOW_ONLY_WORKING=1` for "In Use".
    static let reachWhenIsolated = env["MEOW_ONLY_WORKING"] == "1" ? SessionReach.inUse : SessionReach.saved(env["MEOW_REACH"])

    /// Where Meow keeps its files.
    static var dataFolder: URL {
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Meow")
    }
}
