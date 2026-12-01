import AppKit
import Foundation

// Original vector artwork, rendered as packaged icon assets. No UI is opened.
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let set = root.appendingPathComponent("Quota.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        NSColor(calibratedRed: 0.07, green: 0.15, blue: 0.19, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 212, yRadius: 212).fill()
        let heights: [CGFloat] = [260, 420, 580]
        for (index, height) in heights.enumerated() {
            let x = CGFloat(230 + index * 206)
            NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.65, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 220, width: 152, height: height), xRadius: 42, yRadius: 42).fill()
            NSColor(calibratedRed: 0.69, green: 0.96, blue: 0.88, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 220 + height - 70, width: 152, height: 70), xRadius: 34, yRadius: 34).fill()
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
