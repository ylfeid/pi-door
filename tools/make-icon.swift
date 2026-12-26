// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
typealias P = NSPoint
func oval(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
var layer = 0

func raspberry() {
    let cg = NSGraphicsContext.current!.cgContext
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    let blue = NSColor(red: 0.10, green: 0.47, blue: 1, alpha: 1)
    let teal = NSColor(red: 0.08, green: 0.80, blue: 0.62, alpha: 1)
    func paint(_ p: NSBezierPath, _ c: NSColor, on l: Int) { cg.setBlendMode(l == layer ? .normal : .clear); c.setFill(); p.fill() }
    func cutLine(_ p: NSBezierPath, _ w: CGFloat) { cg.setBlendMode(.clear); p.lineWidth = w; p.lineJoinStyle = .round; p.stroke() }
    let gap: CGFloat = 2.2
    let rows: [(CGFloat, Int, CGFloat)] = [(8.5, 3, 15), (21.5, 4, 15.5), (36, 5, 15.3), (50.5, 6, 14.8), (64.5, 5, 15.3), (75, 4, 14)]
    for (y, n, step) in rows { for i in 0..<n {
        let c = oval(50 + (CGFloat(i) - CGFloat(n - 1) / 2) * step, y - (n == 3 && i == 1 ? 3 : 0), 8.8)
        cutLine(c, gap * 2); paint(c, blue, on: 0)
    } }
    let stem = NSBezierPath(); stem.move(to: P(x: 47.5, y: 80)); stem.line(to: P(x: 47.5, y: 92))
    stem.curve(to: P(x: 53, y: 101), controlPoint1: P(x: 47.5, y: 96), controlPoint2: P(x: 49, y: 100))
    stem.line(to: P(x: 57, y: 97.5)); stem.curve(to: P(x: 53, y: 90), controlPoint1: P(x: 54, y: 95.5), controlPoint2: P(x: 53, y: 93)); stem.line(to: P(x: 53, y: 80)); stem.close()
    cutLine(stem, gap * 2); paint(stem, teal, on: 1)
    for (deg, len) in [(-88, 33), (88, 33), (-132, 27), (132, 27), (180, 25)] as [(CGFloat, CGFloat)] {
        let l = NSBezierPath(); l.move(to: P(x: 0, y: -3))
        l.curve(to: P(x: 0, y: len), controlPoint1: P(x: -10, y: 3), controlPoint2: P(x: -6, y: len * 0.6))
        l.curve(to: P(x: 0, y: -3), controlPoint1: P(x: 6, y: len * 0.6), controlPoint2: P(x: 10, y: 3))
        var t = AffineTransform(translationByX: 50, byY: 82); t.rotate(byDegrees: deg); l.transform(using: t)
        cutLine(l, gap * 2); paint(l, teal, on: 1)
    }
    cg.endTransparencyLayer()
}

for (i, name) in ["berry", "leaves"].enumerated() {
    layer = i
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); let s: CGFloat = 1024 * 0.74
    t.translateX(by: 512 - s / 2, yBy: 512 - s * 0.49); t.scale(by: s / 100); t.concat()
    raspberry()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name).png"))
}
