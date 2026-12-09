import AppKit

let outputPath = CommandLine.arguments[1]
let width = 540
let height = 320
let scale = 2

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width * scale,
    pixelsHigh: height * scale,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Could not allocate bitmap image representation.")
}
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
let graphicsContext = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = graphicsContext
let ctx = graphicsContext.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Clean Apple-native studio surface (high luminance ensures crisp dark Finder labels).
let canvas = NSRect(x: 0, y: 0, width: width, height: height)
NSGradient(
    starting: NSColor(calibratedRed: 0.973, green: 0.976, blue: 0.984, alpha: 1),
    ending: NSColor(calibratedRed: 0.937, green: 0.941, blue: 0.953, alpha: 1)
)!.draw(in: canvas, angle: -90)

// Minimal rounded chevron arrow optically centered between app icon (148) and Applications (392).
let arrow = NSBezierPath()
arrow.lineWidth = 2.6
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
let y = 178.0
arrow.move(to: NSPoint(x: 249, y: y))
arrow.line(to: NSPoint(x: 289, y: y))
arrow.move(to: NSPoint(x: 279, y: y + 9.5))
arrow.line(to: NSPoint(x: 290, y: y))
arrow.line(to: NSPoint(x: 279, y: y - 9.5))
NSColor(calibratedRed: 0.549, green: 0.573, blue: 0.620, alpha: 0.92).setStroke()
arrow.stroke()

NSGraphicsContext.restoreGraphicsState()

let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: outputPath))
