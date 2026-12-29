import AppKit
import Combine
import SwiftUI

/// The window of the card that answers Claude, beside the widget.
extension PanelController {
    func setUpAsks() {
        let host = HoverHostingView(rootView: AskWindowView(center: asks, store: store, open: { [weak self] ask in
            guard let self else { return }
            let session = self.store.sessions.first { $0.id == ask.sessionID }
            self.asks.close()
            if let session { self.store.jump(to: session) }
        }, answer: { [weak self] ask, answer in
            guard let self, case .elsewhere(let question, _) = ask.kind,
                  let session = self.store.sessions.first(where: { $0.id == ask.sessionID }) else { return }
            self.asks.close()
            guard let id = OneTap.appID(session) else { return self.store.jump(to: session) }
            OneTap.press(answer, of: question, session: id, open: { self.store.jump(to: session) }, goesOn: { [weak self] in
                self?.store.sessions.first { $0.id == session.id }.map { $0.status != .thinking } ?? false
            }, failed: { [weak self] in
                guard let self else { return }
                self.store.missed(session.id, question)
                if self.asks.shown == nil, let q = self.store.endQuestions[session.id] { self.asks.show(session, q) }
            })
        }, sized: { [weak self] size in
            DispatchQueue.main.async {
                self?.askSize = size
                self?.placeAsk()
            }
        }))
        host.sizingOptions = []
        askPanel.contentView = host
        askWatch = asks.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            if self.asks.shown != self.store.held { self.store.letGo() }
            self.placeAsk()
        }
        askFollow = store.$sessions.receive(on: DispatchQueue.main).sink { [weak self] in self?.asks.follow($0) }
    }

    /// A click on a session (or Return): one that needs the user opens its card, a finished one its last message, any
    /// other opens itself.
    func go(to session: Session) {
        guard session.status == .waiting else {
            let mood = CatMood(status: session.status, unseen: session.unseen, failed: session.failed)
            if mood == .seen || mood == .ready {
                guard asks.shown != session.id else { return asks.close() }
                asks.showLast(session, store.lastMessage(of: session))
                store.markSeen(session.id)
                return setExpanded(true)
            }
            asks.close()
            return store.jump(to: session)
        }
        asks.show(session, store.endQuestions[session.id])
        if asks.shown != nil { setExpanded(true) } // (the list stays open beside its card)
    }

    /// Beside the strip (or the open list), level with the session's cat; beside the cat when minimized.
    func placeAsk() {
        guard let ask = asks.card, widgetShown, let visible = currentScreen?.visibleFrame else {
            guard askPanel.isVisible else { return }
            askPanel.orderOut(nil)
            askOutside.map(NSEvent.removeMonitor)
            askOutside = nil
            return hoverChanged() // (the list may close now)
        }
        // A click in another app closes the card, as it closes a menu.
        // (Not in the tests: whoever uses the Mac meanwhile would close the test's cards.)
        if askOutside == nil, !Config.isolated {
            askOutside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.asks.close() }
        }
        let size = askSize.height > 1 ? askSize : CGSize(width: AskCard.width, height: 300)
        let beside = expanded ? listRect.union(style == .button ? circleRect : listRect) : circleRect
        let left = beside.midX > visible.midX
        let level = style == .strip ? listRect.maxY - (stripSlot(of: ask.sessionID) ?? Metrics.markSlot) + 28 : circleRect.maxY
        let x = left ? beside.minX - Metrics.gap - size.width : beside.maxX + Metrics.gap
        let y = min(max(level - size.height, visible.minY + Metrics.edge), visible.maxY - Metrics.edge - size.height)
        let frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height.rounded(.up))
        if askPanel.frame != frame { askPanel.setFrame(frame, display: true) }
        if !askPanel.isVisible { askPanel.orderFrontRegardless() }
    }
}
