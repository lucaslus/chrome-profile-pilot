import AppKit

enum StatusBarIcon {
    static func image(updateAvailable: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setFillColor(NSColor.black.cgColor)

            // Three segments and a central lens keep the browser recognizable in a single color.
            ctx.saveGState()
            ctx.translateBy(x: 8.25, y: 9.5)
            ctx.fillEllipse(in: CGRect(x: -7.75, y: -7.75, width: 15.5, height: 15.5))
            ctx.setBlendMode(.clear)
            ctx.fillEllipse(in: CGRect(x: -3.65, y: -3.65, width: 7.3, height: 7.3))
            ctx.setLineWidth(1.15)
            for _ in 0..<3 {
                ctx.move(to: CGPoint(x: 0, y: 3.1))
                ctx.addLine(to: CGPoint(x: 8, y: 3.1))
                ctx.strokePath()
                ctx.rotate(by: 2 * .pi / 3)
            }
            ctx.setBlendMode(.normal)
            ctx.fillEllipse(in: CGRect(x: -2.4, y: -2.4, width: 4.8, height: 4.8))
            ctx.restoreGState()

            // Leave a clear gutter between the badge and the browser at menu-bar size.
            ctx.setBlendMode(.clear)
            ctx.fillEllipse(in: CGRect(x: 9.5, y: -1.7, width: 11.6, height: 12))
            ctx.setBlendMode(.normal)
            if updateAvailable {
                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineWidth(1.9)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.move(to: CGPoint(x: 14.8, y: 8.3))
                ctx.addLine(to: CGPoint(x: 14.8, y: 1.9))
                ctx.move(to: CGPoint(x: 11.9, y: 4.7))
                ctx.addLine(to: CGPoint(x: 14.8, y: 1.8))
                ctx.addLine(to: CGPoint(x: 17.7, y: 4.7))
                ctx.strokePath()
            } else {
                ctx.fillEllipse(in: CGRect(x: 12.85, y: 4.9, width: 4.5, height: 4.5))
                ctx.move(to: CGPoint(x: 11.1, y: 0.65))
                ctx.addQuadCurve(to: CGPoint(x: 15, y: 4.1), control: CGPoint(x: 11.1, y: 4.1))
                ctx.addQuadCurve(to: CGPoint(x: 18.9, y: 0.65), control: CGPoint(x: 18.9, y: 4.1))
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Chrome Profile Pilot"
        return image
    }
}
