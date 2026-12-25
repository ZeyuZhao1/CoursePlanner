import AppKit
import Foundation

// A small calendar glyph drawn in the Mac icon safe area.
let target = URL(fileURLWithPath: CommandLine.arguments[1])
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
}
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let n = size * scale
        let factor = CGFloat(n) / 1024
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let gc = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = gc
        gc.cgContext.scaleBy(x: factor, y: factor)
        let base = rect(98, 98, 828, 828, 193)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = color(20, 36, 66, 0.36)
        shadow.shadowBlurRadius = 30 * factor
        shadow.shadowOffset = NSSize(width: 0, height: -12 * factor)
        shadow.set()
        color(35, 94, 217).setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors: [color(73, 206, 250), color(27, 120, 249), color(64, 65, 205)])!.draw(in: base, angle: -65)
        color(246, 252, 255, 0.60).setStroke()
        base.lineWidth = 4
        base.stroke()
        let sheet = rect(207, 213, 610, 574, 96)
        color(12, 46, 155, 0.25).setFill()
        rect(207, 192, 610, 574, 96).fill()
        NSGradient(colors: [color(255, 255, 255), color(210, 236, 255)])!.draw(in: sheet, angle: -90)
        color(56, 126, 231, 0.17).setFill()
        rect(208, 627, 608, 6, 3).fill()
        for x in [331, 641] {
            color(22, 90, 188).setFill()
            rect(CGFloat(x), 695, 52, 138, 26).fill()
            color(241, 255, 255).setFill()
            rect(CGFloat(x + 5), 705, 42, 126, 21).fill()
        }
        color(66, 133, 246).setFill()
        rect(268, 422, 141, 147, 30).fill()
        color(83, 96, 232).setFill()
        rect(268, 275, 141, 111, 30).fill()
        color(33, 188, 165).setFill()
        rect(442, 275, 140, 294, 30).fill()
        color(235, 140, 40).setFill()
        rect(615, 379, 141, 190, 30).fill()
        NSGraphicsContext.current = nil
        let filename = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: target.appendingPathComponent(filename))
    }
}
