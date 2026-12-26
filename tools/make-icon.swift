// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
typealias P = NSPoint
func oval(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
func arch(_ cx: CGFloat, _ hw: CGFloat, _ y0: CGFloat, _ top: CGFloat) -> NSBezierPath {
    let p = NSBezierPath(); p.move(to: P(x: cx - hw, y: y0)); p.line(to: P(x: cx - hw, y: top - hw))
    p.appendArc(withCenter: P(x: cx, y: top - hw), radius: hw, startAngle: 180, endAngle: 0, clockwise: true)
    p.line(to: P(x: cx + hw, y: y0)); p.close(); return p
}
var layer = 0

func house() {
    let cg = NSGraphicsContext.current!.cgContext
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    let red = NSColor(red: 0.89, green: 0.11, blue: 0.36, alpha: 1)
    let wine = NSColor(red: 0.55, green: 0.04, blue: 0.22, alpha: 1)
    let green = NSColor(red: 0.30, green: 0.64, blue: 0.27, alpha: 1)
    func paint(_ p: NSBezierPath, _ c: NSColor) { cg.setBlendMode(c == [red, green, wine][layer] ? .normal : .clear); c.setFill(); p.fill() }
    func cut(_ p: NSBezierPath) { cg.setBlendMode(.clear); p.fill() }
    func cutLine(_ p: NSBezierPath, _ w: CGFloat) { cg.setBlendMode(.clear); p.lineWidth = w; p.lineJoinStyle = .round; p.stroke() }
    let gap: CGFloat = 2.2
    cg.saveGState()
    cg.clip(to: CGRect(x: -10, y: 2, width: 120, height: 120))
    let rows: [(CGFloat, Int, CGFloat)] = [(7, 3, 15.5), (21.5, 4, 15.5), (36, 5, 15.3), (50.5, 6, 14.8), (64.5, 5, 15.3), (75, 4, 14)]
    for (y, n, step) in rows { for i in 0..<n {
        let c = oval(50 + (CGFloat(i) - CGFloat(n - 1) / 2) * step, y, 8.8)
        cutLine(c, gap * 2); paint(c, red)
    } }
    cg.restoreGState()
    let stem = NSBezierPath(); stem.move(to: P(x: 47.5, y: 80)); stem.line(to: P(x: 47.5, y: 92))
    stem.curve(to: P(x: 53, y: 101), controlPoint1: P(x: 47.5, y: 96), controlPoint2: P(x: 49, y: 100))
    stem.line(to: P(x: 57, y: 97.5)); stem.curve(to: P(x: 53, y: 90), controlPoint1: P(x: 54, y: 95.5), controlPoint2: P(x: 53, y: 93)); stem.line(to: P(x: 53, y: 80)); stem.close()
    cutLine(stem, gap * 2); paint(stem, green)
    for (deg, len) in [(-88, 33), (88, 33), (-132, 27), (132, 27), (180, 25)] as [(CGFloat, CGFloat)] {
        let l = NSBezierPath(); l.move(to: P(x: 0, y: -3))
        l.curve(to: P(x: 0, y: len), controlPoint1: P(x: -10, y: 3), controlPoint2: P(x: -6, y: len * 0.6))
        l.curve(to: P(x: 0, y: -3), controlPoint1: P(x: 6, y: len * 0.6), controlPoint2: P(x: 10, y: 3))
        var t = AffineTransform(translationByX: 50, byY: 82); t.rotate(byDegrees: deg); l.transform(using: t)
        cutLine(l, gap * 2); paint(l, green)
    }
    cut(arch(50, 14, 0, 39)); paint(arch(50, 10.8, 2, 35.8), wine)
    cut(oval(50, 25, 4)); cut(oval(56.4, 13, 1.8))
    cg.endTransparencyLayer()
}

for (i, name) in ["berry", "leaves", "door"].enumerated() {
    layer = i
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); let s: CGFloat = 1024 * 0.74
    t.translateX(by: 512 - s / 2, yBy: 512 - s * 0.515); t.scale(by: s / 100); t.concat()
    house()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name).png"))
}
