import SwiftUI

/// What a cat shows. Gray: leave it alone (pink rises and falls in one that works). All pink: your turn, and its badge says why.
enum CatMood: Equatable {
    case asks, ready, error, working, seen
    /// Meow's own sign, not a session's: a pink paw, with a number when there is one to show.
    case own(Int)

    /// A session's mood, from its state and whether the user has gone to it since it changed.
    init(status: SessionStatus, unseen: Bool, failed: Bool) {
        switch status {
        case .waiting: self = .asks
        case .thinking: self = .working
        case .done: self = !unseen ? .seen : failed ? .error : .ready
        }
    }

    /// How many sessions wait for the user in any way: they ask, they failed, or they finished and were not opened.
    static func waiting(_ sessions: [Session]) -> Int { sessions.filter { $0.status == .waiting || $0.marked }.count }

    var pink: Bool { self != .working && self != .seen }

    /// Its place in the list: the pink ones first (what asks, then what finished or failed), then working, then seen.
    var rank: Int {
        switch self {
        case .asks: return 0
        case .error, .ready, .own: return 1
        case .working: return 2
        case .seen: return 3
        }
    }
}

/// The pixel cat, on a 16 by 16 grid.
enum CatArt {
    static let rows = [
        "................",
        ".#........#.....",
        ".##......##.....",
        ".###....###.....",
        ".##########.....",
        ".##########.....",
        ".##########.....",
        ".##########.....",
        ".##########.....",
        ".##########.....",
        ".##########..#..",
        ".##########.##..",
        ".############...",
        "..ddd..ddd......",
    ]
    /// Meow's logo, a paw, as (x, y, width, height) on a 12 by 10 grid. (scripts/make-icon.swift draws the same one.)
    static let logo: [(x: Double, y: Double, width: Double, height: Double)] = [
        (0, 2, 2, 3), (3, 0, 2, 3), (7, 0, 2, 3), (10, 2, 2, 3),
        (4, 4, 4, 1), (3, 5, 6, 1), (2, 6, 8, 3), (3, 9, 2, 1), (7, 9, 2, 1),
    ]
    private static let ink = Color(hex: 0x1A1423)
    private static let leftEye = 3, rightEye = 8

    /// Each run of the body, as (x, y, width, is a paw).
    static let runs: [(x: Int, y: Int, width: Int, paw: Bool)] = rows.enumerated().flatMap { y, row in
        var found: [(x: Int, y: Int, width: Int, paw: Bool)] = []
        for (x, cell) in row.enumerated() where cell != "." {
            let paw = cell == "d"
            if let last = found.last, last.x + last.width == x, last.paw == paw {
                found[found.count - 1].width += 1
            } else {
                found.append((x, y, 1, paw))
            }
        }
        return found
    }

    /// How many rows of a working cat are pink, from its feet up: it fills and empties, a whole pixel at a time.
    static func level(at time: TimeInterval) -> Int {
        let part = time.truncatingRemainder(dividingBy: fillEvery) / fillEvery
        return Int(((1 - cos(part * 2 * .pi)) / 2 * 13).rounded())
    }

    static let fillEvery: TimeInterval = 3.2

    /// When, in one filling and emptying, the pink moves by a pixel, and to where.
    static func fillSteps() -> [(at: TimeInterval, level: Int)] {
        var steps: [(at: TimeInterval, level: Int)] = [(0, level(at: 0))]
        for i in 1..<Int(fillEvery * 100) where level(at: Double(i) / 100) != steps.last!.level { steps.append((Double(i) / 100, level(at: Double(i) / 100))) }
        return steps
    }

    static func draw(_ mood: CatMood, in context: inout GraphicsContext, size: CGSize, level: Int = 0) {
        let unit = min(size.width, size.height) / 16
        func fill(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
            // (No smoothing between neighbours: the pixels must not show seams.)
            context.fill(Path(CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit)),
                         with: .color(color), style: FillStyle(antialiased: false))
        }
        let body = Color(hex: mood.pink ? 0xFF93AE : 0x928CA1)
        if case .own = mood {
            for part in logo { fill(part.x + 0.5, part.y + 3, part.width, part.height, body) }
            badge(mood, in: &context, unit: unit)
            return
        }
        for run in runs {
            let pink = mood.pink || (mood == .working && run.y >= rows.count - level)
            let color = run.paw ? Color(hex: pink ? 0xC95B7B : 0x625C70) : pink ? Color(hex: 0xFF93AE) : body
            fill(Double(run.x), Double(run.y), Double(run.width), 1, color)
        }
        for eye in [Double(leftEye), Double(rightEye)] {
            switch mood {
            case .own:
                break
            case .asks, .working:
                fill(eye, 6, 1, 2, ink)
            case .ready:
                fill(eye - 1, 7, 1, 1, ink)
                fill(eye, 6, 1, 1, ink)
                fill(eye + 1, 7, 1, 1, ink)
            case .error:
                for (x, y) in [(-1.0, 6.0), (1, 6), (0, 7), (-1, 8), (1, 8)] { fill(eye + x, y, 1, 1, ink) }
            case .seen:
                fill(eye - 1, 7, 3, 1, ink)
            }
        }
        if mood == .working {
            fill(2, 10, 8, 4, Theme.chipText)
            fill(5, 11, 2, 1, Theme.violetFill)
        } else {
            fill(5, mood == .error ? 10 : 9, 2, 1, ink)
        }
        badge(mood, in: &context, unit: unit)
    }

    private static func badge(_ mood: CatMood, in context: inout GraphicsContext, unit: CGFloat) {
        let color: Color, symbol: String
        switch mood {
        case .asks: (color, symbol) = (Theme.violetFill, "questionmark")
        case .ready: (color, symbol) = (Color(hex: 0x23874B), "checkmark")
        case .error: (color, symbol) = (Color(hex: 0xD93636), "exclamationmark")
        case .own(let count) where count > 0:
            let box = CGRect(x: 9.8 * unit, y: -2.2 * unit, width: 6.6 * unit, height: 6.4 * unit)
            context.fill(Path(roundedRect: box, cornerRadius: unit), with: .color(Theme.violetFill))
            let number = Text(count > 9 ? "9+" : "\(count)").font(.system(size: 5 * unit, weight: .bold)).foregroundColor(.white)
            context.draw(number, at: CGPoint(x: box.midX, y: box.midY))
            return
        case .working, .seen, .own: return
        }
        let box = CGRect(x: 10.6 * unit, y: 0, width: 5.4 * unit, height: 5.4 * unit)
        context.fill(Path(roundedRect: box, cornerRadius: unit * 0.8), with: .color(color))
        let sign = Text(Image(systemName: symbol)).font(.system(size: 3.9 * unit, weight: .heavy)).foregroundColor(.white)
        context.draw(sign, at: CGPoint(x: box.midX, y: box.midY))
    }
}

/// A cat of any size. One that asks hops now and then, and pink rises and falls in one that works.
struct CatView: View {
    let mood: CatMood
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rowsFolded) private var folded

    var body: some View {
        let still = reduceMotion || folded
        let moving = mood == .asks && !still, filling = mood == .working && !still
        GeometryReader { place in
            let side = min(place.size.width, place.size.height)
            Group {
                if moving || filling {
                    MovingCat(mood: mood, side: side)
                } else {
                    Canvas { context, _ in Self.draw(mood, side: side, level: 5, in: &context) }
                }
            }
            .frame(width: side * 1.25, height: side * 1.25)
            .position(x: place.size.width / 2, y: place.size.height / 2)
        }
        .accessibilityHidden(true)
    }
}

extension CatView {
    /// The cat in a place 1.25 times its side: it stands in the middle, and its badge reaches past the edge.
    static func draw(_ mood: CatMood, side: Double, level: Int, in context: inout GraphicsContext) {
        context.translateBy(x: side * (0.125 + 1.5 / 16), y: side * (0.125 + 0.5 / 16))
        CatArt.draw(mood, in: &context, size: CGSize(width: side, height: side), level: level)
    }
}

/// A cat that hops or fills, moved by Core Animation from pictures made once: the app does nothing while it plays.
/// (Drawn anew in SwiftUI, each step cost a layout of the whole list: a fifth of a processor core.)
private struct MovingCat: NSViewRepresentable {
    let mood: CatMood
    let side: Double

    func makeNSView(context: Context) -> MovingCatView { MovingCatView() }
    func updateNSView(_ view: MovingCatView, context: Context) { view.show(mood, side: side) }
}

final class MovingCatView: NSView {
    private let cat = CALayer()
    private var shown: (mood: CatMood, side: Double, scale: Double)?
    private var wanted: (mood: CatMood, side: Double)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(cat)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Clicks and the pointer belong to the row.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mood: CatMood, side: Double) {
        wanted = (mood, side)
        guard let window, side > 0 else { return }
        let scale = Double(window.backingScaleFactor)
        if let shown, shown == (mood, side, scale) { return }
        shown = (mood, side, scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cat.removeAllAnimations()
        cat.contentsScale = scale
        cat.frame = CGRect(x: 0, y: 0, width: side * 1.25, height: side * 1.25)
        cat.contents = Self.picture(mood, side: side, level: 5, scale: scale)
        cat.add(mood == .working ? Self.fill(mood, side: side, scale: scale) : Self.hop(side: side, up: layer?.contentsAreFlipped() == true ? -1 : 1), forKey: "move")
        CATransaction.commit()
    }

    // (A layer loses its animations when its window goes away.)
    override func viewDidMoveToWindow() { again() }
    override func viewDidChangeBackingProperties() { again() }
    private func again() {
        shown = nil
        if let wanted { show(wanted.mood, side: wanted.side) }
    }

    /// Every cat keeps the same time, whenever it began.
    private static func loop(_ animation: CAKeyframeAnimation, every period: Double) -> CAKeyframeAnimation {
        animation.duration = period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.timeOffset = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        return animation
    }

    private static func fill(_ mood: CatMood, side: Double, scale: Double) -> CAAnimation {
        let steps = CatArt.fillSteps()
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.calculationMode = .discrete
        animation.values = steps.map { picture(mood, side: side, level: $0.level, scale: scale) as Any }
        animation.keyTimes = (steps.map { NSNumber(value: $0.at / CatArt.fillEvery) }) + [1]
        return loop(animation, every: CatArt.fillEvery)
    }

    private static func hop(side: Double, up: Double) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.y")
        let frames = 12, every = 1.8, long = 0.4
        var heights: [Double] = [], times: [NSNumber] = []
        for i in 0...frames {
            let part = Double(i) / Double(frames)
            heights.append(sin(part * Double.pi) * side * 0.07 * up)
            times.append(NSNumber(value: part * long / every))
        }
        animation.values = heights + [0]
        animation.keyTimes = times + [1]
        return loop(animation, every: every)
    }

    private static var pictures: [String: CGImage] = [:]
    private static func picture(_ mood: CatMood, side: Double, level: Int, scale: Double) -> CGImage? {
        let key = "\(mood) \(side) \(level) \(scale)"
        if let made = pictures[key] { return made }
        let renderer = ImageRenderer(content: Canvas { context, _ in CatView.draw(mood, side: side, level: level, in: &context) }
            .frame(width: side * 1.25, height: side * 1.25))
        renderer.scale = scale
        let made = renderer.cgImage
        if pictures.count > 200 { pictures = [:] }
        pictures[key] = made
        return made
    }
}
