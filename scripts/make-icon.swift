// Masks assets/icon-master.png into Apple's macOS app icon grid (824x824 continuous squircle centered in 1024x1024 with subtle glass rim + shadow).
// Usage: swift scripts/make-icon.swift <input-master.png> <output-1024.png>
import AppKit

guard CommandLine.arguments.count == 3,
      let src = NSImage(contentsOfFile: CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("Usage: swift scripts/make-icon.swift <input.png> <output.png>\n".utf8))
    exit(2)
}

let outPath = CommandLine.arguments[2]
let canvas: CGFloat = 1024
let body: CGFloat = 824
let radius: CGFloat = 185.4

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(canvas),
    pixelsHigh: Int(canvas),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let inset = (canvas - body) / 2
let rect = NSRect(x: inset, y: inset, width: body, height: body)
let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

// macOS native subtle drop shadow
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 24
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.black.setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// Clip and draw full-bleed artwork cleanly inside the macOS squircle
NSGraphicsContext.saveGraphicsState()
shape.addClip()
src.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)

// Subtle Liquid Glass specular inner rim
let border = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: radius - 1.5, yRadius: radius - 1.5)
border.lineWidth = 3
NSColor.white.withAlphaComponent(0.16).setStroke()
border.stroke()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
