import Foundation
import Network

/// A tiny HTTP server on 127.0.0.1 that receives one POST per Claude Code hook event.
/// Only requests carrying the `X-Meow` header are accepted: the hook script and the Chrome
/// extension send it, while a web page can't (browsers block custom headers to another origin unless the
/// server allows them, and this one never does).
final class HookServer {
    private var listener: NWListener
    private let port: UInt16
    private let onEvent: (Data, [String: String]) -> Void
    private let queue = DispatchQueue(label: "Meow.HookServer")
    /// A POST to /ask: its connection is held until `answer` is called. `onGone`: its hook was stopped.
    var onAsk: ((UUID, Data, [String: String]) -> Void)?
    var onGone: ((UUID) -> Void)?
    private var held: [UUID: NWConnection] = [:]

    init(port: UInt16, onEvent: @escaping (Data, [String: String]) -> Void) throws {
        self.port = port
        listener = try Self.makeListener(port: port)
        self.onEvent = onEvent
    }

    private static func makeListener(port: UInt16) throws -> NWListener {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port) ?? .any
        )
        return try NWListener(using: params)
    }

    func start() {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(on: connection, buffer: Data())
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed(let error) = state else { return }
            // (The port still held by a Meow that is quitting, say: without the server no hook is heard,
            // so it tries again until it can listen.)
            NSLog("Meow: server failed: \(error); trying again")
            self?.queue.asyncAfter(deadline: .now() + 2) { self?.restart() }
        }
        listener.start(queue: queue)
    }

    private func restart() {
        listener.cancel()
        guard let fresh = try? Self.makeListener(port: port) else {
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.restart() }
            return
        }
        listener = fresh
        start()
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if buf.count > 2 << 20 { connection.cancel(); return } // nothing we expect is this large

            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(decoding: buf[buf.startIndex..<headerEnd.lowerBound], as: UTF8.self)
                var headers: [String: String] = [:]
                for line in headerText.components(separatedBy: "\r\n").dropFirst() {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[key] = value
                }
                let length = max(0, Int(headers["content-length"] ?? "") ?? 0)
                let body = Data(buf[headerEnd.upperBound...])
                if body.count >= length {
                    // Only what was addressed to this Mac by number or as "localhost": a web page that
                    // points a name of its own at 127.0.0.1 is not let in.
                    let host = (headers["host"] ?? "127.0.0.1").lowercased()
                    let local = ["127.0.0.1", "localhost"].contains { host == $0 || host.hasPrefix($0 + ":") }
                    let ours = local && headers["x-meow"] != nil && headerText.hasPrefix("POST ")
                    if ours, headerText.hasPrefix("POST /ask "), let onAsk = self.onAsk {
                        let id = UUID()
                        self.held[id] = connection
                        self.watch(connection, id)
                        onAsk(id, Data(body.prefix(length)), headers)
                        return
                    }
                    if ours { self.onEvent(Data(body.prefix(length)), headers) }
                    self.respond(on: connection, ok: ours)
                    return
                }
            }

            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: buf)
        }
    }

    /// Answers a held ask (with nothing, to leave it to Claude) and lets it go.
    func answer(_ id: UUID, _ body: Data) {
        queue.async {
            guard let connection = self.held.removeValue(forKey: id) else { return }
            self.respond(on: connection, ok: true, body: body)
        }
    }

    /// Lets every held ask go without an answer, before the app quits.
    func releaseAll() {
        queue.sync {
            for connection in held.values { respond(on: connection, ok: true) }
            held = [:]
        }
        Thread.sleep(forTimeInterval: 0.1) // (the replies are on their way out)
    }

    /// Nothing more comes on a held connection but its end: the hook was stopped.
    private func watch(_ connection: NWConnection, _ id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, isComplete, error in
            guard let self, self.held[id] != nil else { return }
            guard isComplete || error != nil else { return self.watch(connection, id) }
            self.held[id] = nil
            connection.cancel()
            self.onGone?(id)
        }
    }

    /// Joins the server to the asks it brings and the list of sessions.
    func connect(to asks: AskCenter, store: SessionStore) {
        asks.reply = { [weak self] id, body in self?.answer(id, body) }
        asks.onAnswered = { [weak store] in store?.answered($0) }
        onGone = { id in DispatchQueue.main.async { asks.gone(id) } }
        onAsk = { [weak self, weak store] id, body, headers in
            DispatchQueue.main.async {
                let taken = asks.take(id, body: body, headers: headers)
                store?.handle(body: body, headers: headers)
                if !taken { self?.answer(id, Data()) }
            }
        }
    }

    private func respond(on connection: NWConnection, ok: Bool, body: Data = Data()) {
        let status = ok ? "200 OK" : "403 Forbidden"
        let response = "HTTP/1.1 \(status)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8) + body, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
