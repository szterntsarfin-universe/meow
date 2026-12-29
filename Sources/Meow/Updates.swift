import AppKit
import SwiftUI

/// New versions of Meow. It reads WHATS-NEW.md on Meow's GitHub page when it starts and once a day
/// (unless "Check for New Versions" is off); when that names
/// a higher version than this one, a row under the list says so. Nothing is downloaded before the user presses Update.
/// Then the new version is downloaded and built beside the old one, which stays until the build is done.
final class Updates {
    struct News: Equatable {
        let version: Int
        /// What is new since the user's version, newest first.
        let notes: [String]
    }

    enum State: Equatable {
        case none, ready(News), working, failed(News)

        var news: News? {
            switch self {
            case .ready(let news), .failed(let news): return news
            case .none, .working: return nil
            }
        }
    }

    struct Source {
        let news, code: URL
        static let github = Source(news: URL(string: "https://raw.githubusercontent.com/szterntsarfin-universe/meow/main/WHATS-NEW.md")!,
                                   code: URL(string: "https://github.com/szterntsarfin-universe/meow/archive/refs/heads/main.zip")!)
    }

    private(set) static var shared: Updates?
    /// The version number this app was built with. Nil in a bare build (the tests).
    static var installed = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap { Int($0) }

    private let store: SessionStore
    private let source: Source
    private let mine: Int
    private var timer: Timer?
    private var checked = Date.distantPast

    init(store: SessionStore, source: Source = .github, mine: Int) {
        self.store = store
        self.source = source
        self.mine = mine
    }

    /// Call once, at launch. (Not in the tests' throwaway home: they connect nowhere.)
    static func start(store: SessionStore) {
        guard shared == nil, !Config.isolated, let installed else { return }
        let updates = Updates(store: store, mine: installed)
        shared = updates
        updates.check()
        // (Every hour it looks whether a day has passed: a Mac that slept does not lose count.)
        updates.timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak updates] _ in
            guard let updates, Date().timeIntervalSince(updates.checked) > 24 * 3600 else { return }
            updates.check()
        }
    }

    /// The versions above `mine` in WHATS-NEW.md ("## 3", then "- " lines). Nil when there is none.
    static func news(in text: String, after mine: Int) -> News? {
        var newest = 0, reading: Int?, notes: [String] = []
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") {
                reading = line.hasPrefix("## ") ? Int(line.dropFirst(3).trimmingCharacters(in: .whitespaces)) : nil
                newest = max(newest, reading ?? 0)
            } else if let reading, reading > mine, line.hasPrefix("- "), notes.count < 8 {
                notes.append(String(line.dropFirst(2).prefix(160)))
            }
        }
        return newest > mine ? News(version: newest, notes: notes) : nil
    }

    // MARK: - Looking

    func check() {
        guard store.checksUpdates else { return }
        checked = Date()
        var request = URLRequest(url: source.news, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Meow", forHTTPHeaderField: "User-Agent") // (nothing about the Mac or its user)
        URLSession(configuration: .ephemeral).dataTask(with: request) { [weak self] data, response, _ in
            guard let data, (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true,
                  let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.heard(text) }
        }.resume()
    }

    func heard(_ text: String) {
        guard store.checksUpdates, store.update != .working else { return } // (switched off while it asked)
        store.updateHeard = true
        guard let news = Self.news(in: text, after: mine) else { return store.update = .none }
        if store.update.news != news { store.update = .ready(news) }
    }

    // MARK: - Asking

    /// Says what is new and what an update does, and updates on a yes. "Not Now" takes the row away until the
    /// next version; the menu keeps the item.
    func offer() {
        guard let news = store.update.news else { return }
        let alert = Self.window(news, asksAgain: Self.asksAgain)
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        if alert.runModal() == .alertFirstButtonReturn { install() } else { store.skippedUpdate = news.version }
    }

    static func window(_ news: News, asksAgain: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Update Meow?"
        alert.informativeText = "It takes a minute or two. Meow closes and comes back by itself."
        let view = NSHostingView(rootView: UpdateNotes(news: news, asksAgain: asksAgain))
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        alert.accessoryView = view
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Not Now")
        return alert
    }

    /// Whether macOS will take the new version for a new app, and ask for its permissions again: so it does, unless
    /// this Mac has a certificate of its own for Meow (scripts/local-signing.sh).
    static var asksAgain: Bool {
        !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Keychains/meow-signing.keychain-db")
    }

    // MARK: - Updating

    /// Downloads the code and runs its installer, which builds, replaces and restarts Meow. It goes on when this
    /// Meow quits. What it said is kept in update.log.
    static let script = """
    set -euo pipefail
    WORK="$MEOW_WORK"; rm -rf "$WORK"; mkdir -p "$WORK"; trap 'rm -rf "$WORK"' EXIT
    curl -fsSL --max-time 180 -o "$WORK/meow.zip" "$MEOW_CODE"
    ditto -x -k "$WORK/meow.zip" "$WORK/code"
    cd "$WORK"/code/*/
    bash install.sh
    """

    func install() {
        guard let news = store.update.news else { return }
        store.update = .working
        let fm = FileManager.default, log = Config.dataFolder.appendingPathComponent("update.log")
        try? fm.createDirectory(at: Config.dataFolder, withIntermediateDirectories: true)
        fm.createFile(atPath: log.path, contents: nil)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = ["-c", Self.script]
        run.environment = ["HOME": Config.home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
                           "MEOW_WORK": Config.dataFolder.appendingPathComponent("update").path, "MEOW_CODE": source.code.absoluteString]
        run.standardInput = FileHandle.nullDevice
        if let out = try? FileHandle(forWritingTo: log) { run.standardOutput = out; run.standardError = out }
        run.terminationHandler = { [weak self] done in
            // (When it worked, this Meow is gone by now.)
            DispatchQueue.main.async { self?.store.update = done.terminationStatus == 0 ? .none : .failed(news) }
        }
        do { try run.run() } catch { store.update = .failed(news) }
    }
}

/// In the window that offers an update: what is new, and that the permission is asked for again.
struct UpdateNotes: View {
    let news: Updates.News
    let asksAgain: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What\u{2019}s new").font(.system(size: 13, weight: .semibold))
            ForEach(Array(news.notes.enumerated()), id: \.offset) { _, note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\u{2022}")
                    Text(note).fixedSize(horizontal: false, vertical: true)
                }
            }
            if asksAgain {
                VStack(alignment: .leading, spacing: 4) {
                    Label("You will need to give permission again", systemImage: "hand.raised.fill").font(.system(size: 12, weight: .semibold))
                    Text("Your Mac sees each new version as a new app. After the update, open Meow\u{2019}s list, press Open, and turn Meow on in Accessibility.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                .padding(.top, 4)
            }
        }
        .font(.system(size: 12))
        .frame(width: 300, alignment: .leading)
    }
}

extension SessionStore {
    /// Whether the row about a new version shows: not once the user said "Not Now" to that version.
    var showsUpdate: Bool {
        if case .ready(let news) = update { return news.version != skippedUpdate }
        return update != .none
    }
}

extension SessionList {
    /// The row under the list about a new version, by where the update stands.
    static func updateCard(_ state: Updates.State, bare: Bool, action: @escaping () -> Void) -> PermissionCard {
        var card = PermissionCard(bare: bare, symbol: "arrow.down.circle", title: "New version of Meow",
                                  detail: "See what\u{2019}s new", button: "Update", action: action)
        switch state {
        case .working:
            card.title = "Updating Meow\u{2026}"
            card.detail = "A minute or two, then it comes back"
            card.button = ""
        case .failed:
            card.title = "The update did not work"
            card.detail = "Your Meow is as it was"
            card.button = "Retry"
        case .none, .ready: break
        }
        return card
    }
}
