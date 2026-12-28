// Draws Resources/AppIcon.icns: the pink paw on Meow's dark tile. Run: swift scripts/make-icon.swift
import AppKit
let paw = [(0, 2, 2, 3), (3, 0, 2, 3), (7, 0, 2, 3), (10, 2, 2, 3), (4, 4, 4, 1), (3, 5, 6, 1), (2, 6, 8, 3), (3, 9, 2, 1), (7, 9, 2, 1)]
func color(_ h: Int) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
let set = NSTemporaryDirectory() + "Meow.iconset"
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [1, 2].map { (p, $0) } }) {
    let n = points * scale, s = CGFloat(n)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color(0x211C31).setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18).fill()
    let u = s * 0.045, left = s / 2 - 6 * u, top = s / 2 + 5 * u
    func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Int) {
        color(c).setFill()
        NSRect(x: left + CGFloat(x) * u, y: top - CGFloat(y + h) * u, width: CGFloat(w) * u + 0.3, height: CGFloat(h) * u + 0.3).fill()
    }
    for (x, y, w, h) in paw { box(x, y, w, h, 0xFF93AE) }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(set)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
for n in [16, 32, 48, 128] {
    let from = n == 48 ? "128x128" : "\(n)x\(n)"
    let s = Process(); s.executableURL = URL(fileURLWithPath: "/usr/bin/sips"); s.standardOutput = FileHandle.nullDevice
    s.arguments = ["-z", "\(n)", "\(n)", "\(set)/icon_\(from).png", "--out", "chrome-extension/icons/icon-\(n).png"]
    try! s.run(); s.waitUntilExit()
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit(); print("icon", p.terminationStatus)
