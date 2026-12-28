import Foundation

/// Follows the conversation with Dot, the ChatGPT app's own agent. It isn't in the app's list of chats (it is a room of
/// messages, kept on the server), but the app's log says when a message is sent to it and when one arrives.
/// Only the room's id, times and event names are used; the log holds no message text, and nothing is stored.
/// What it can't tell: whether Dot asks something, or goes on working after a first reply.
final class DotLog {
    struct Room: Equatable {
        /// When your last message went out, while no answer to it has come.
        var asked: Date?
        var last: Date

        /// No answer for an hour: it isn't coming, or was never logged.
        func working(now: Date) -> Bool { asked.map { now.timeIntervalSince($0) < 3600 } ?? false }
    }

    private let root: URL
    private var offsets: [String: UInt64] = [:]
    private(set) var rooms: [String: Room] = [:]

    init(root: URL = ChatGPTLog.root) { self.root = root }

    /// The rooms as the logs of the last days tell it (at most a week; each file is read on from where it was left).
    func read(since cutoff: Date, now: Date = Date()) -> [String: Room] {
        var lines: [(Date, String)] = []
        for file in files(since: cutoff, now: now) { lines += newLines(file) }
        // (Several files are written at the same time: by time, not by file.)
        for (at, line) in lines.sorted(by: { $0.0 < $1.0 }) { handle(line, at: at) }
        return rooms
    }

    /// <root>/<yyyy>/<MM>/<dd>/….log, with UTC dates.
    private func files(since cutoff: Date, now: Date) -> [URL] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy/MM/dd"
        let days = min(7, max(1, Int((now.timeIntervalSince(cutoff) / 86400).rounded(.up))))
        return (0...days).flatMap { back -> [URL] in
            let day = root.appendingPathComponent(f.string(from: now.addingTimeInterval(Double(-back) * 86400)))
            return ((try? FileManager.default.contentsOfDirectory(at: day, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "log" }
        }
    }

    private static let marks = [Data("roomKind=dot".utf8), Data("forward show kind=agent-message".utf8)]

    private func newLines(_ file: URL) -> [(Date, String)] {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return [] }
        defer { try? handle.close() }
        let start = offsets[file.path] ?? 0
        guard size > start, (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd(),
              let end = data.lastIndex(of: UInt8(ascii: "\n")) else { return [] } // only whole lines
        offsets[file.path] = start + UInt64(end - data.startIndex + 1)
        return data[...end].split(separator: UInt8(ascii: "\n")).compactMap { raw in
            guard Self.marks.contains(where: { raw.range(of: $0) != nil }) else { return nil }
            let line = String(decoding: raw, as: UTF8.self)
            return ChatGPTWatcher.iso.date(from: String(line.prefix { $0 != " " })).map { ($0, line) }
        }
    }

    private func handle(_ line: String, at: Date) {
        if line.contains("kind=agent-message") { // a notification: orbit-message-["…","user-…","<room>","<message>"]
            let parts = line.components(separatedBy: "\"")
            guard line.contains("orbit-message-"), parts.count > 5, rooms[parts[5]] != nil else { return }
            answered(parts[5], at: at)
            return
        }
        guard let room = field("roomId", line), room != "undefined" else { return }
        let outcome = field("outcome", line)
        switch field("stage", line) {
        case "client.send":
            if outcome == "started" { rooms[room] = Room(asked: at, last: at) }
            else if outcome == "failure" { rooms[room]?.asked = nil }
        case "client.pubsub_received":
            // Your own message comes back as "success" without a reply's length; what others wrote is "unmatched".
            if outcome == "unmatched" || Int(field("replyTextCharacters", line) ?? "") != nil { answered(room, at: at) }
        case "client.first_response":
            // Any answer, one without text (a reaction) too. (Its "timeout" is said even when an answer came.)
            if outcome == "success" { answered(room, at: at) }
        default: break
        }
    }

    private func answered(_ room: String, at: Date) {
        rooms[room] = Room(asked: nil, last: max(at, rooms[room]?.last ?? at))
    }

    private func field(_ name: String, _ line: String) -> String? {
        guard let r = line.range(of: " \(name)=") else { return nil }
        let v = line[r.upperBound...].prefix { $0 != " " }
        return v.isEmpty ? nil : String(v)
    }
}
