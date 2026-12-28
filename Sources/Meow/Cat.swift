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
        let part = time.truncatingRemainder(dividingBy: 3.2) / 3.2
        return Int(((1 - cos(part * 2 * .pi)) / 2 * 13).rounded())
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
            TimelineView(CatTimes(hops: moving, fills: filling)) { timeline in
                Canvas { context, _ in
                    // The cat itself stands in the middle of its place; its badge reaches past the edge.
                    context.translateBy(x: side * (0.125 + 1.5 / 16), y: side * (0.125 + 0.5 / 16))
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    if moving {
                        let t = time.truncatingRemainder(dividingBy: CatTimes.hopEvery)
                        context.translateBy(x: 0, y: t < 0.4 ? -sin(t / 0.4 * .pi) * side * 0.07 : 0)
                    }
                    CatArt.draw(mood, in: &context, size: CGSize(width: side, height: side), level: filling ? CatArt.level(at: time) : 5)
                }
                .frame(width: side * 1.25, height: side * 1.25)
            }
            .position(x: place.size.width / 2, y: place.size.height / 2)
        }
        .accessibilityHidden(true)
    }
}

/// The moments a cat has to be drawn again: only while it hops, and as a working one's pink moves by a pixel.
/// (Each drawing costs a pass over the whole window, so a cat that stands still asks for none.)
struct CatTimes: TimelineSchedule {
    static let hopEvery: TimeInterval = 1.8
    var hops = false, fills = false

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var time = start.timeIntervalSinceReferenceDate, first = true
        return AnyIterator {
            if first { first = false; return start }
            if hops {
                let next = time + 1.0 / 30, part = next.truncatingRemainder(dividingBy: Self.hopEvery)
                // (One look after the hop, so the cat lands; then nothing until the next.)
                time = part < 0.4 + 2.0 / 30 ? next : next - part + Self.hopEvery
            } else if fills {
                let level = CatArt.level(at: time)
                repeat { time += 1.0 / 30 } while CatArt.level(at: time) == level
            } else { return nil }
            return Date(timeIntervalSinceReferenceDate: time)
        }
    }
}
