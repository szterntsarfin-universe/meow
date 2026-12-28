import AppKit
import SwiftUI

/// What the x says: Meow is hidden, and how to get it back. (Not "in the menu bar" first: macOS leaves out
/// the icons that don't fit beside the notch, without a word.)
struct HiddenNoteView: View {
    static let width: CGFloat = 300
    let back: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meow is hidden").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
            Text("To bring it back:").font(.system(size: 12.5)).ink(.quiet)
            VStack(alignment: .leading, spacing: 5) {
                Text("•  Press ⌘ Space, type Meow, press Return")
                Text("•  Or tell Claude Code: \u{201C}open Meow\u{201D}")
            }
            .font(.system(size: 12.5, weight: .medium)).foregroundColor(.white)
            HStack(spacing: 8) {
                button("OK", filled: true, action: close)
                button("Undo", filled: false, action: back)
            }
            .padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .modifier(Surface(shape: RoundedRectangle(cornerRadius: 18, style: .continuous), shadow: (0.3, 8, 3)))
        .padding(HiddenNote.room)
    }

    private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundColor(.white)
                .padding(.horizontal, 14).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(filled ? Color(red: 0.43, green: 0.33, blue: 0.9) : Color.white.opacity(0.12)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointer(.pointingHand)
    }
}

/// Its window, where the widget was. It stays until OK, or goes by itself after a while.
final class HiddenNote {
    static let room: CGFloat = 18
    static let time: TimeInterval = 20
    private(set) var panel: FloatingPanel?
    private var going: DispatchWorkItem?

    /// `place`: where the widget was, on the screen whose usable part is `visible`.
    func show(at place: NSRect, in visible: NSRect, back: @escaping () -> Void) {
        close()
        let view = HiddenNoteView(back: { [weak self] in self?.close(); back() }, close: { [weak self] in self?.close() })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let right = place.midX > visible.midX
        let x = right ? visible.maxX - size.width : visible.minX
        let y = min(max(place.maxY + Self.room - size.height, visible.minY), visible.maxY - size.height)
        let panel = FloatingPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
        let work = DispatchWorkItem { [weak self] in self?.close() }
        going = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time, execute: work)
    }

    func close() {
        going?.cancel()
        going = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
