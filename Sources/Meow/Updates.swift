import AppKit
import SwiftUI

/// New versions of Meow, only when the user asks ("Check for New Version…" in the menu): Meow connects to nothing by
/// itself. It reads WHATS-NEW.md on Meow's GitHub page and says that this is the newest version, or what is new in a
/// newer one. On a yes that one is downloaded and built beside the old one, which stays until the build is done.
final class Updates {
    struct News: Equatable {
        let version: Int
        /// What is new since the user's version, newest first.
        let notes: [String]
    }

    /// What asking brought.
    enum Answer: Equatable { case newer(News), newest, unreachable }

    /// How an update goes, for the row under the list.
    enum State: Equatable { case none, working, failed(News) }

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
    private var asking = false

    init(store: SessionStore, source: Source = .github, mine: Int) {
        self.store = store
        self.source = source
        self.mine = mine
    }

    /// Call once, at launch. It only makes the menu's item work. (Not in the tests' throwaway home.)
    static func start(store: SessionStore) {
        guard shared == nil, !Config.isolated, let installed else { return }
        shared = Updates(store: store, mine: installed)
    }

    /// What WHATS-NEW.md ("## 3", then "- " lines) says to someone who has version `mine`.
    static func read(_ text: String, mine: Int) -> Answer {
        var newest = 0, reading: Int?, notes: [String] = []
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") {
                reading = line.hasPrefix("## ") ? Int(line.dropFirst(3).trimmingCharacters(in: .whitespaces)) : nil
                newest = max(newest, reading ?? 0)
            } else if let reading, reading > mine, line.hasPrefix("- "), notes.count < 8 {
                notes.append(String(line.dropFirst(2).prefix(160)))
            }
        }
        // (A page without any version is not that file.)
        return newest == 0 ? .unreachable : newest > mine ? .newer(News(version: newest, notes: notes)) : .newest
    }

    // MARK: - Asking

    /// "Check for New Version…": asks, and shows the answer. A second click while it asks does nothing.
    func check() {
        guard !asking, store.update != .working else { return }
        asking = true
        ask { [weak self] answer in
            self?.asking = false
            self?.show(answer)
        }
    }

    func ask(_ done: @escaping (Answer) -> Void) {
        var request = URLRequest(url: source.news, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Meow", forHTTPHeaderField: "User-Agent") // (nothing about the Mac or its user)
        URLSession(configuration: .ephemeral).dataTask(with: request) { [mine] data, response, _ in
            let fine = (response as? HTTPURLResponse).map { $0.statusCode == 200 } ?? true
            let text = fine ? data.flatMap { String(data: $0, encoding: .utf8) } : nil
            DispatchQueue.main.async { done(text.map { Self.read($0, mine: mine) } ?? .unreachable) }
        }.resume()
    }

    func show(_ answer: Answer) {
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        store.update = .none // (the row of a try that failed goes)
        guard case .newer(let news) = answer else {
            _ = Self.window(answer, mine: mine).runModal()
            return
        }
        if Self.window(news, asksAgain: Self.asksAgain).runModal() == .alertFirstButtonReturn { install(news) }
    }

    /// Nothing to update to: this is the newest, or GitHub did not answer.
    static func window(_ answer: Answer, mine: Int) -> NSAlert {
        let alert = NSAlert()
        if answer == .newest {
            alert.messageText = "No new version"
            alert.informativeText = "You have the newest Meow, version \(mine)."
        } else {
            alert.messageText = "Could not check"
            alert.informativeText = "Meow could not reach its page on GitHub. Check your internet and try again."
        }
        alert.addButton(withTitle: "OK")
        return alert
    }

    static func window(_ news: News, asksAgain: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "There is a new version of Meow"
        alert.informativeText = "Updating takes a minute or two. Meow closes and comes back by itself."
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

    func install(_ news: News) {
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

extension SessionList {
    /// The row under the list while an update goes on, or after one that failed.
    static func updateCard(_ state: Updates.State, bare: Bool, action: @escaping () -> Void) -> PermissionCard {
        var card = PermissionCard(bare: bare, symbol: "arrow.down.circle", title: "Updating Meow\u{2026}",
                                  detail: "A minute or two, then it comes back", button: "", action: action)
        if case .failed = state {
            card.title = "The update did not work"
            card.detail = "Your Meow is as it was"
            card.button = "Retry"
        }
        return card
    }
}
