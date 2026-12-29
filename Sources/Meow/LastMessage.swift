import AppKit
import SwiftUI

/// The last thing Claude wrote in a finished session, for the card a click on its cat opens. Read when it is
/// clicked, or held in memory only: Meow writes it nowhere.
enum LastMessage {
    static let most = 6000

    /// From the session's own transcript on this Mac (its last part only), or nil.
    static func ofSession(_ id: String, in configDirs: [String]) -> String? {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        for dir in configDirs {
            let projects = URL(fileURLWithPath: dir).appendingPathComponent("projects")
            for project in (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
                let file = project.appendingPathComponent(id + ".jsonl")
                guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
                defer { try? handle.close() }
                let size = (try? handle.seekToEnd()) ?? 0
                try? handle.seek(toOffset: size > 1_000_000 ? size - 1_000_000 : 0)
                if let data = try? handle.readToEnd(), let text = last(in: data) { return text }
            }
        }
        return nil
    }

    static func last(in data: Data) -> String? {
        for line in data.split(separator: 10).reversed() {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  entry["type"] as? String == "assistant", entry["isSidechain"] as? Bool != true,
                  let parts = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            let words = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { return words }
        }
        return nil
    }

    /// As the card shows it: bold stays bold, a heading is bold, a link is its words (nothing in it can be clicked).
    static func shown(_ text: String) -> AttributedString {
        let cut = text.count > most ? String(text.prefix(most)) + "…" : text
        let lines = cut.components(separatedBy: "\n").map { line -> String in
            var line = line.replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            if let mark = line.range(of: #"^\s*#{1,6}\s+"#, options: .regularExpression) {
                line = "**" + line[mark.upperBound...].replacingOccurrences(of: "**", with: "") + "**"
            }
            return line.replacingOccurrences(of: #"^(\s*)[-*]\s+"#, with: "$1•  ", options: .regularExpression)
        }
        let joined = lines.joined(separator: "\n")
        var out = (try? AttributedString(markdown: joined, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(joined)
        for run in out.runs where run.link != nil { out[run.range].link = nil }
        return out
    }

    /// The room the text takes at `width`, up to a limit; past that it scrolls.
    static func height(_ text: AttributedString, width: CGFloat) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        let plain = NSAttributedString(string: String(text.characters), attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .paragraphStyle: style])
        let box = plain.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return min(ceil(box.height) + 6, 240)
    }
}

extension SessionStore {
    /// What a finished session's card shows; nil when Meow cannot see it (ChatGPT, Dot).
    func lastMessage(of s: Session) -> String? {
        if s.id.hasPrefix(ChatGPTWatcher.idPrefix) { return nil }
        return lastMessages[s.id] ?? LastMessage.ofSession(s.id, in: HistoryScanner.configDirs())
    }

    /// Its last message was looked at: that is seeing it. (Its row stays put while the card is open: see `held`.)
    func markSeen(_ id: String) {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].unseen else { return }
        var list = sessions
        list[i].unseen = false
        held = id
        sessions = sorted(list)
    }
}
