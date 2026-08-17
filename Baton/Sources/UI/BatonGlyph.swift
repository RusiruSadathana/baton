import AppKit

/// The baton mark, drawn as a menu bar template image.
///
/// Deliberately drawn rather than shipped as a PNG: a template image has to be
/// crisp at whatever size and backing scale the menu bar asks for, and macOS
/// tints it itself for light mode, dark mode and the highlighted state. Drawing
/// on demand gives all of that for free and keeps the mark in one place — this
/// is the same geometry as the app icon in `assets/make-icon.swift`, minus the
/// background and the shading, which do not survive at 18 points.
enum BatonGlyph {

    /// A template image sized for the menu bar. `isTemplate` is what lets
    /// macOS recolour it, so the glyph is drawn in flat black and nothing else.
    static func menuBarImage(height: CGFloat = 18) -> NSImage {
        let size = NSSize(width: height, height: height)
        let image = NSImage(size: size, flipped: false) { _ in
            draw(in: size)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(in size: NSSize) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let s = min(size.width, size.height)

        ctx.setShouldAntialias(true)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)

        // Handle low and left, tip high and right, matching the app icon.
        let handle = CGPoint(x: s * 0.245, y: s * 0.235)
        let tip    = CGPoint(x: s * 0.845, y: s * 0.835)
        let dx = tip.x - handle.x, dy = tip.y - handle.y
        let length = (dx * dx + dy * dy).squareRoot()
        let dir  = CGPoint(x: dx / length, y: dy / length)
        let perp = CGPoint(x: -dir.y, y: dir.x)

        let halfAtHandle = s * 0.052
        let halfAtTip    = s * 0.024

        // Motion streaks, one per finger. They carry most of the "gesture" in
        // the mark, so they stay chunky enough to survive a 16 point menu bar.
        ctx.setLineCap(.round)
        ctx.setLineWidth(s * 0.075)
        for index in 0..<3 {
            let offset = s * (0.170 + 0.118 * CGFloat(index))
            let start  = s * (0.10 + 0.085 * CGFloat(index))
            let run    = s * (0.44 - 0.095 * CGFloat(index))
            let from = CGPoint(x: handle.x + dir.x * start - perp.x * offset,
                               y: handle.y + dir.y * start - perp.y * offset)
            let to = CGPoint(x: from.x + dir.x * run, y: from.y + dir.y * run)
            ctx.setAlpha(0.92 - 0.17 * CGFloat(index))
            ctx.move(to: from)
            ctx.addLine(to: to)
            ctx.strokePath()
        }
        ctx.setAlpha(1)

        // Tapered shaft.
        let shaft = CGMutablePath()
        shaft.move(to: CGPoint(x: handle.x + perp.x * halfAtHandle,
                               y: handle.y + perp.y * halfAtHandle))
        shaft.addLine(to: CGPoint(x: tip.x + perp.x * halfAtTip,
                                  y: tip.y + perp.y * halfAtTip))
        shaft.addArc(tangent1End: tip,
                     tangent2End: CGPoint(x: tip.x - perp.x * halfAtTip,
                                          y: tip.y - perp.y * halfAtTip),
                     radius: halfAtTip)
        shaft.addLine(to: CGPoint(x: handle.x - perp.x * halfAtHandle,
                                  y: handle.y - perp.y * halfAtHandle))
        shaft.closeSubpath()
        ctx.addPath(shaft)
        ctx.fillPath()

        // Grip bulb.
        let bulbRadius = s * 0.100
        let bulb = CGPoint(x: handle.x - dir.x * bulbRadius * 0.35,
                           y: handle.y - dir.y * bulbRadius * 0.35)
        ctx.addEllipse(in: CGRect(x: bulb.x - bulbRadius, y: bulb.y - bulbRadius,
                                  width: bulbRadius * 2, height: bulbRadius * 2))
        ctx.fillPath()
    }
}
