// Draws the app icon at every size the asset catalog needs.
// Usage: swift scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
import AppKit

let sizes = [16, 32, 64, 128, 256, 512, 1024]

func drawIcon(size: Int) -> Data? {
    let side = CGFloat(size)
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return nil }
    NSGraphicsContext.current = context
    let scale = side / 1024

    // The standard macOS icon shape: a rounded square inside a margin.
    let tile = NSRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185 * scale, yRadius: 185 * scale)
    NSGradient(
        starting: NSColor(red: 0.36, green: 0.42, blue: 0.98, alpha: 1),
        ending: NSColor(red: 0.30, green: 0.16, blue: 0.72, alpha: 1))?.draw(in: tilePath, angle: -75)

    func card(width: CGFloat, height: CGFloat, degrees: CGFloat, alpha: CGFloat, shadow: Bool) {
        let transform = NSAffineTransform()
        transform.translateX(by: 512 * scale, yBy: 500 * scale)
        transform.rotate(byDegrees: degrees)
        transform.concat()
        let rect = NSRect(x: -width / 2 * scale, y: -height / 2 * scale, width: width * scale, height: height * scale)
        let path = NSBezierPath(roundedRect: rect, xRadius: 56 * scale, yRadius: 56 * scale)
        if shadow {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = 40 * scale
            shadow.shadowOffset = NSSize(width: 0, height: -16 * scale)
            shadow.set()
            NSColor.white.withAlphaComponent(alpha).setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.white.withAlphaComponent(alpha).setFill()
            path.fill()
        }
        transform.invert()
        transform.concat()
    }

    card(width: 440, height: 560, degrees: 12, alpha: 0.45, shadow: false)
    card(width: 440, height: 560, degrees: -4, alpha: 1, shadow: true)

    // A tick on the front card.
    let tick = NSBezierPath()
    tick.lineWidth = 44 * scale
    tick.lineCapStyle = .round
    tick.lineJoinStyle = .round
    tick.move(to: NSPoint(x: 400 * scale, y: 470 * scale))
    tick.line(to: NSPoint(x: 480 * scale, y: 390 * scale))
    tick.line(to: NSPoint(x: 630 * scale, y: 590 * scale))
    NSColor(red: 0.30, green: 0.30, blue: 0.85, alpha: 1).setStroke()
    tick.stroke()

    NSGraphicsContext.current = nil
    return bitmap.representation(using: .png, properties: [:])
}

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
for size in sizes {
    guard let data = drawIcon(size: size) else { fatalError("Could not draw \(size)") }
    try data.write(to: folder.appending(path: "icon_\(size).png"))
}
