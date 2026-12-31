import AppKit
import SwiftUI

/// New versions of Meow, only when the user asks ("Check for New Version…" in the menu): Meow connects to nothing by
/// itself. It reads WHATS-NEW.md on Meow's GitHub page and says that this is the newest version, or what is new in a
/// newer one, with the way to that page. It never downloads or installs anything: the user does.
final class Updates {
    struct News: Equatable {
        let version: Int
        /// What is new since the user's version, newest first.
        let notes: [String]
    }

    /// What asking brought.
    enum Answer: Equatable { case newer(News), newest, unreachable }

    static let page = URL(string: "https://github.com/szterntsarfin-universe/meow")!
    static let list = URL(string: "https://raw.githubusercontent.com/szterntsarfin-universe/meow/main/WHATS-NEW.md")!

    private(set) static var shared: Updates?
    /// The version number this app was built with. Nil in a bare build (the tests).
    static var installed = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap { Int($0) }

    private let source: URL
    private let mine: Int
    private var asking = false

    init(source: URL = Updates.list, mine: Int) {
        self.source = source
        self.mine = mine
    }

    /// Call once, at launch. It only makes the menu's item work. (Not in the tests' throwaway home.)
    static func start() {
        guard shared == nil, !Config.isolated, let installed else { return }
        shared = Updates(mine: installed)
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
        guard !asking else { return }
        asking = true
        ask { [weak self] answer in
            self?.asking = false
            self?.show(answer)
        }
    }

    func ask(_ done: @escaping (Answer) -> Void) {
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Meow", forHTTPHeaderField: "User-Agent") // (nothing about the Mac or its user)
        URLSession(configuration: .ephemeral).dataTask(with: request) { [mine] data, response, _ in
            let fine = (response as? HTTPURLResponse).map { $0.statusCode == 200 } ?? true
            let text = fine ? data.flatMap { String(data: $0, encoding: .utf8) } : nil
            DispatchQueue.main.async { done(text.map { Self.read($0, mine: mine) } ?? .unreachable) }
        }.resume()
    }

    func show(_ answer: Answer) {
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        guard case .newer(let news) = answer else {
            _ = Self.window(answer, mine: mine).runModal()
            return
        }
        if Self.window(news, asksAgain: Self.asksAgain).runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.page) }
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
        alert.informativeText = "To get it, download it from Meow\u{2019}s page on GitHub and install it as you did the first time."
        let view = NSHostingView(rootView: UpdateNotes(news: news, asksAgain: asksAgain))
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        alert.accessoryView = view
        alert.addButton(withTitle: "Open GitHub")
        alert.addButton(withTitle: "Not Now")
        return alert
    }

    /// Whether macOS will take the new version for a new app, and ask for its permissions again: so it does, unless
    /// this Mac has a certificate of its own for Meow (scripts/local-signing.sh).
    static var asksAgain: Bool {
        !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Keychains/meow-signing.keychain-db")
    }
}

/// In the window about a new version: what is new, and that the permission is asked for again.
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
                    Text("Your Mac sees each new version as a new app. After installing, open Meow\u{2019}s list, press Open, and turn Meow on in Accessibility.")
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
