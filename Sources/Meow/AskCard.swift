import SwiftUI

/// The card beside the widget with what Claude waits on: a permission, or its multiple-choice questions.
/// Only a click answers, never a key. To answer in words, open the session.
struct AskCard: View {
    static let width: CGFloat = 440

    let ask: PendingAsk
    let session: String
    /// Where it runs ("Codex", "Claude app"), for one Meow cannot answer.
    var place = ""
    /// How many more this session waits for.
    let more: Int
    let center: AskCenter
    let openClaude: () -> Void
    /// Whether the answers to a question at the end of a turn can be given here: yes, once macOS allows it, or not.
    enum Tap { case on, off, never }
    var oneTap = Tap.never
    var answerThere: (EndQuestion.Answer) -> Void = { _ in }

    @State private var step = 0
    @State private var picked: [Int: Set<String>] = [:]
    /// A card that comes up under a click meant for something else does not take that click.
    @State private var armed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !ask.said.isEmpty { box("What Claude said just before", ask.said, lines: 4) }
            switch ask.kind {
            case .permission(_, let byClaude, let detail, let verdict): permission(byClaude, detail, verdict)
            case .questions(let questions): question(questions[min(step, questions.count - 1)], of: questions)
            case .elsewhere(let question, let inClaude): elsewhere(question, inClaude)
            case .last(let text): last(text)
            }
        }
        .padding(20)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.ring, lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { armed = true } }
    }

    private var headline: String {
        switch ask.kind {
        case .permission(let title, _, _, _): return title
        case .elsewhere, .last: return "" // (it comes after what was done)
        case .questions(let questions): return questions[min(step, questions.count - 1)].text
        }
    }

    private var line: String {
        if case .last = ask.kind { return place.isEmpty ? session : "\(session) · \(place)" }
        if case .elsewhere = ask.kind { return place.isEmpty ? session : "\(session) · \(place)" }
        guard case .questions(let questions) = ask.kind else { return "\(session) wants to" }
        return "\(session) has a question" + (questions.count > 1 ? " (\(step + 1) of \(questions.count))" : "")
    }

    private var finished: Bool {
        if case .last = ask.kind { return true }
        return false
    }

    private var header: some View {
        HStack(alignment: headline.isEmpty ? .center : .top, spacing: headline.isEmpty ? 10 : 14) {
            CatView(mood: finished ? .seen : .asks).frame(width: headline.isEmpty ? 40 : 56, height: headline.isEmpty ? 40 : 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(line).font(.system(size: 12, weight: .medium)).foregroundColor(Color(hex: 0xCDBFFF)).lineLimit(1)
                if !headline.isEmpty {
                    Text(headline).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if more > 0 {
                    Text("\(more) more waiting").font(.system(size: 11)).foregroundColor(Theme.secondary)
                }
            }
            Spacer(minLength: 0)
            Button { center.close() } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(finished ? "Close" : "Close: it goes on waiting")
            .accessibilityLabel("Close")
        }
    }

    // MARK: A permission

    @ViewBuilder private func permission(_ byClaude: Bool, _ detail: String, _ verdict: AskVerdict) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("Exactly what will run")
            ScrollView {
                Text(detail).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.chipText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: Self.detailHeight(detail))
            .background(plate)
            if byClaude { caption("The title above was written by Claude") }
        }
        if case .openClaude(let why) = verdict {
            Text(why).font(.system(size: 13)).foregroundColor(Color(hex: 0xFFB4B4)).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
            if verdict == .canAllow {
                CardButton("Allow once", .main) { center.allow(ask) }.disabled(!armed)
                CardButton("Deny", .plain) { center.deny(ask) }.disabled(!armed)
                CardButton("Open session", .plain, action: openClaude)
            } else {
                CardButton("Open session", .main, action: openClaude)
                CardButton("Deny", .plain) { center.deny(ask) }.disabled(!armed)
            }
        }
    }

    /// The box fits its text, up to nine lines; past that it scrolls.
    static func detailHeight(_ text: String) -> CGFloat {
        let columns = 50
        let lines = text.components(separatedBy: "\n").reduce(0) { $0 + max(1, ($1.count + columns - 1) / columns) }
        return CGFloat(min(lines, 9)) * 15 + 26
    }

    // MARK: Only to open

    /// Like the box in Claude: what was done, the question, its answers. The answers are buttons when Meow can press
    /// the box's own (see `OneTap`), else plain lines: the answer is given there.
    @ViewBuilder private func elsewhere(_ q: EndQuestion, _ inClaude: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !q.recap.isEmpty {
                Text(q.recap).font(.system(size: 13)).foregroundColor(Theme.secondary).lineSpacing(2)
                    .lineLimit(6).fixedSize(horizontal: false, vertical: true)
            }
            Text(q.text).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        if oneTap == .on, !q.answers.isEmpty, !q.missed {
            answers(q)
            link("Write my own answer in Claude", openClaude)
        } else {
            if !q.answers.isEmpty { lines(q) }
            if q.missed {
                Text("Your tap didn't get through. Answer it in Claude.")
                    .font(.system(size: 13)).foregroundColor(Color(hex: 0xFFB4B4)).fixedSize(horizontal: false, vertical: true)
            }
            CardButton(inClaude ? "Answer in Claude" : "Open session", .main, symbol: "arrow.up.right", action: openClaude)
            if oneTap == .off, !q.answers.isEmpty { link("Answer from here: allow it in System Settings", OneTap.requestPermission) }
        }
    }

    // MARK: A finished session

    /// Its last message, or, when Meow cannot see it, where to read it.
    @ViewBuilder private func last(_ text: String?) -> some View {
        let app = place.isEmpty ? "its app" : place
        let chatGPT = ask.sessionID.hasPrefix(ChatGPTWatcher.idPrefix)
        if let text {
            let shown = LastMessage.shown(text)
            VStack(alignment: .leading, spacing: 6) {
                caption("Last message")
                ScrollView {
                    Text(shown).font(.system(size: 13)).foregroundColor(Theme.chipText).lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(height: LastMessage.height(shown, width: Self.width - 64) + 24)
                .background(plate)
            }
        } else {
            Text(chatGPT ? "Meow can't see messages in \(app). Open \(app) to read it." : "Meow can't see this message. Open the session to read it.")
                .font(.system(size: 14)).foregroundColor(Theme.chipText).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
            CardButton(chatGPT ? "Open \(app)" : "Open session", .main, symbol: "arrow.up.right", action: openClaude)
            CardButton("Close", .plain) { center.close() }
        }
    }

    @ViewBuilder private func answers(_ q: EndQuestion) -> some View {
        if q.answers.count <= 2, q.answers.allSatisfy({ $0.note.isEmpty }) {
            let buttons = ForEach(Array(q.answers.enumerated()), id: \.offset) { i, one in
                CardButton(one.label, i == 0 ? .main : .plain) { answer(one) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            .disabled(!armed)
        } else {
            VStack(spacing: 8) {
                ForEach(Array(q.answers.enumerated()), id: \.offset) { i, one in
                    Button { answer(one) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(one.label).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                            if !one.note.isEmpty {
                                Text(one.note).font(.system(size: 12)).foregroundColor(i == 0 ? Color(hex: 0xE6E0FF) : Theme.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(i == 0 ? Theme.violetFill : Color(hex: 0x262133)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .disabled(!armed)
        }
    }

    private func answer(_ one: EndQuestion.Answer) {
        if armed { answerThere(one) }
    }

    private func lines(_ q: EndQuestion) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(q.answers.enumerated()), id: \.offset) { i, one in
                if i > 0 { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(one.label).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.chipText)
                    if !one.note.isEmpty {
                        Text(one.note).font(.system(size: 12)).foregroundColor(Theme.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 9)
            }
        }
        .padding(.leading, 14)
        .overlay(alignment: .leading) { Capsule().fill(Theme.violetFill).frame(width: 3) }
        .accessibilityElement(children: .combine)
    }

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 12, weight: .medium))
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).accessibilityHidden(true)
            }
            .foregroundColor(Color(hex: 0xCDBFFF)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Questions

    @ViewBuilder private func question(_ q: AskQuestion, of all: [AskQuestion]) -> some View {
        VStack(spacing: 8) {
            ForEach(q.options, id: \.label) { option in
                let on = picked[step]?.contains(option.label) == true
                Button { pick(option.label, in: q) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.label).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        if !option.note.isEmpty {
                            Text(option.note).font(.system(size: 12)).foregroundColor(Theme.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: on ? 0x3B2F75 : 0x262133)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(on ? Theme.violetLight : .clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        if q.multiple { caption("You can pick more than one") }
        HStack(spacing: 8) {
            CardButton(step + 1 < all.count ? "Next" : "Send", .main) { next(all) }.disabled(!armed || answer(q, step).isEmpty)
            if step > 0 { CardButton("Back", .plain) { step -= 1 } }
            CardButton("Open session", .plain, action: openClaude)
        }
    }

    private func pick(_ label: String, in q: AskQuestion) {
        var now = picked[step] ?? []
        if now.contains(label) { now.remove(label) } else { now = q.multiple ? now.union([label]) : [label] }
        picked[step] = now
    }

    private func answer(_ q: AskQuestion, _ step: Int) -> String {
        q.options.map(\.label).filter { picked[step]?.contains($0) == true }.joined(separator: ", ")
    }

    private func next(_ all: [AskQuestion]) {
        guard armed, !answer(all[step], step).isEmpty else { return }
        if step + 1 < all.count { step += 1; return }
        center.answer(ask, Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1.text, answer($1, $0)) }))
    }

    // MARK: Pieces

    private var plate: some View { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: 0x262133)) }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.secondary)
    }

    private func box(_ title: String, _ text: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            caption(title)
            Text(text).font(.system(size: 13)).foregroundColor(Theme.chipText).lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(plate)
    }
}

private struct CardButton: View {
    enum Look { case main, plain }
    let title: String
    let look: Look
    /// A small sign after the words (an arrow, for what leaves Meow).
    let symbol: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, _ look: Look, symbol: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.look = look
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13, weight: .semibold))
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).accessibilityHidden(true) }
            }
                .foregroundColor(.white)
                .padding(.horizontal, 16).frame(height: 36)
                .background(Capsule().fill(look == .main ? Theme.violetFill : Color(hex: 0x353045)))
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The card's window content: the oldest ask, or nothing. It reports its size, and the window follows.
struct AskWindowView: View {
    @ObservedObject var center: AskCenter
    @ObservedObject var store: SessionStore
    let open: (PendingAsk) -> Void
    let answer: (PendingAsk, EndQuestion.Answer) -> Void
    /// (The tests show the card both ways.)
    static var allowed: () -> Bool = { OneTap.allowed }
    let sized: (CGSize) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let ask = center.card {
                let session = store.sessions.first { $0.id == ask.sessionID }
                AskCard(ask: ask, session: session?.shownTitle ?? "A session", place: session?.sourceLabel ?? "",
                        more: center.asks.filter { $0.sessionID == ask.sessionID }.count - 1, center: center, openClaude: { open(ask) },
                        oneTap: session.flatMap(OneTap.appID) == nil ? .never : Self.allowed() ? .on : .off,
                        answerThere: { answer(ask, $0) })
                    .id(ask.id)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { sized(geo.size) }.onChange(of: geo.size) { sized($0) }
                    })
            }
        }
    }
}
