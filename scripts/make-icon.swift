import AppKit

let output = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
func draw(_ size: Int, path: String) throws {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let outer = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 184, yRadius: 184)
    NSGradient(starting: NSColor(calibratedRed: 0.24, green: 0.42, blue: 0.98, alpha: 1),
               ending: NSColor(calibratedRed: 0.19, green: 0.22, blue: 0.70, alpha: 1))!.draw(in: outer, angle: -70)
    NSColor.white.withAlphaComponent(0.35).setFill()
    NSBezierPath(roundedRect: NSRect(x: 424, y: 286, width: 324, height: 470), xRadius: 58, yRadius: 58).fill()
    NSColor.white.withAlphaComponent(0.58).setFill()
    NSBezierPath(roundedRect: NSRect(x: 350, y: 274, width: 324, height: 470), xRadius: 58, yRadius: 58).fill()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 266, y: 258, width: 324, height: 470), xRadius: 58, yRadius: 58).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor(calibratedRed: 0.25, green: 0.39, blue: 0.90, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 376, y: 516, width: 104, height: 104)).fill()
    NSBezierPath(roundedRect: NSRect(x: 324, y: 356, width: 208, height: 130), xRadius: 64, yRadius: 64).fill()
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for size in [16, 32, 128, 256, 512] {
    try draw(size, path: "\(output)/icon_\(size)x\(size).png")
    try draw(size * 2, path: "\(output)/icon_\(size)x\(size)@2x.png")
}
