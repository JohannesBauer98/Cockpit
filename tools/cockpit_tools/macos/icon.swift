import AppKit
import Foundation

// Render the project's own vector icon at each required macOS asset size.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let transform = NSAffineTransform(); transform.scale(by: CGFloat(pixels) / 1024); transform.concat()
        NSColor(srgbRed: 0.12, green: 0.27, blue: 0.23, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 210, yRadius: 210).fill()
        func layer(_ y: CGFloat, fill: Bool) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 255, y: y + 115)); path.line(to: NSPoint(x: 512, y: y + 245)); path.line(to: NSPoint(x: 769, y: y + 115)); path.line(to: NSPoint(x: 512, y: y - 15)); path.close()
            if fill { NSColor(srgbRed: 0.91, green: 0.96, blue: 0.90, alpha: 1).setFill(); path.fill() }
            else {
                let bottom = NSBezierPath(); bottom.move(to: NSPoint(x: 255, y: y + 115)); bottom.line(to: NSPoint(x: 512, y: y - 15)); bottom.line(to: NSPoint(x: 769, y: y + 115)); bottom.lineWidth = 43; bottom.lineCapStyle = .round; bottom.lineJoinStyle = .round
                NSColor(srgbRed: 0.69, green: 0.83, blue: 0.71, alpha: 1).setStroke(); bottom.stroke()
            }
        }
        layer(480, fill: true); layer(345, fill: false); layer(210, fill: false)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
    }
}
