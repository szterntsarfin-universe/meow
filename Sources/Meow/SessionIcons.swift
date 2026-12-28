import AppKit
import SwiftUI

/// The "Claude is working" mark: a burst of rays that ripples and slowly turns, in Claude's orange.
/// Drawn here (not Anthropic's artwork), after the spinner Claude shows while it thinks.
struct ClaudeSpark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rowsFolded) private var folded

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || folded)) { timeline in
            Canvas { context, size in
                Self.drawRays(in: &context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// The rays at time `t`. A function of its own, with every type spelled out, so the compiler need not
    /// work the whole drawing out inside the view's body (it gave up: "unable to type-check this expression
    /// in reasonable time").
    private static func drawRays(in context: inout GraphicsContext, size: CGSize, time t: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius: Double = Double(min(size.width, size.height)) / 2
        let rays = 10
        let style = StrokeStyle(lineWidth: CGFloat(radius * 0.24), lineCap: .round)
        for i in 0..<rays {
            let angle: Double = Double(i) / Double(rays) * 2 * .pi + t * 0.6
            // A wave runs around the rays, so they stretch and shrink one after another.
            let wave: Double = 0.5 + 0.5 * sin(t * 5 - Double(i) * 1.26)
            let length: Double = radius * (0.5 + 0.5 * wave)
            let inner: Double = radius * 0.14
            let dx: Double = cos(angle), dy: Double = sin(angle)
            var ray = Path()
            ray.move(to: CGPoint(x: Double(center.x) + dx * inner, y: Double(center.y) + dy * inner))
            ray.addLine(to: CGPoint(x: Double(center.x) + dx * length, y: Double(center.y) + dy * length))
            context.stroke(ray, with: .color(Theme.claude), style: style)
        }
    }
}

/// The "ChatGPT or Codex is working" mark: OpenAI's knot, white, turning as slowly as Claude's spark does.
struct OpenAIKnot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rowsFolded) private var folded

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || folded)) { timeline in
            let turn = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.6
            Image(nsImage: Self.knot)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .foregroundColor(.white.opacity(0.96))
                .rotationEffect(.radians(turn.truncatingRemainder(dividingBy: 2 * .pi)))
        }
    }

    private static let knot = NSImage(data: Data(svg.utf8)) ?? NSImage()
    private static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 24 24"><path d="\(outline)"/></svg>
        """
    // (The knot's outline, as one SVG path.) swiftlint:disable:next line_length
    private static let outline = "M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"
}

/// A session's cat (see `CatMood`).
struct StatusDot: View {
    let status: SessionStatus
    var size: CGFloat = Metrics.symbol
    /// Changed since you last went to it: a finished session's icon is then bright, else it steps back.
    var unseen = false
    /// It stopped on an error: a finished session then shows "!" for its check.
    var failed = false
    /// The mouse is on its row: the icon comes up a little, so it does not sink into the row's plate.
    var lifted = false
    /// A ChatGPT or Codex session: while it works it shows OpenAI's knot, not Claude's spark.
    var openAI = false

    var body: some View {
        CatView(mood: CatMood(status: status, unseen: unseen, failed: failed))
            .frame(width: size, height: size)
    }
}

/// The body of a session's icon: a disc lit from above, with a fine bright rim, as the Mac draws its
/// own. Painted, not glass: it sits on the list, which is itself glass.
struct Bead: View {
    let top: Color
    let bottom: Color
    let rimTop: Color
    let rimBottom: Color

    var body: some View {
        Circle().fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [rimTop, rimBottom], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// The plate under one of Meow's own symbols (its mark, a card's sign). Square-cornered where the
/// sessions' icons are round: circles are sessions, squares are Meow.
struct Tile: View {
    /// Solid violet, lit from above: Meow's own sign that something needs you.
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let fill = filled ? [Color(hex: 0x9580FF), Color(hex: 0x6040E8)] : [Theme.violetText.opacity(0.16), Theme.violetText.opacity(0.06)]
        shape.fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(filled ? 0.4 : 0.28), .white.opacity(filled ? 0.02 : 0.03)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Theme.violet.opacity(filled ? 0.35 : 0), radius: 3, x: 0, y: 1)
            .frame(width: Metrics.symbol, height: Metrics.symbol)
    }
}

/// The orange dot of a session that changed since you last went to it, on its icon's top right. A gap
/// is cut out of the icon around it, so the dot stands clear on any surface. (Cut by masking the icon:
/// a gap blended out of the icon would show the glass's own lighter layer through it, a pale ring.)
struct UnseenMark: ViewModifier {
    let shown: Bool

    func body(content: Content) -> some View {
        content
            .mask { Notch(cut: shown).fill(style: FillStyle(eoFill: true)) }
            .overlay(alignment: .topTrailing) {
                Circle().fill(Theme.claude).frame(width: 8, height: 8).offset(x: 0.5, y: -0.5)
                    .scaleEffect(shown ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
            }
            .animation(PanelController.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: shown)
    }

    /// Everything round the icon (with room for its shadow), less the 12 pt circle round the dot.
    private struct Notch: Shape {
        var cut: Bool
        func path(in rect: CGRect) -> Path {
            var path = Path(rect.insetBy(dx: -16, dy: -16))
            if cut { path.addEllipse(in: CGRect(x: rect.maxX - 9.5, y: rect.minY - 2.5, width: 12, height: 12)) }
            return path
        }
    }
}
