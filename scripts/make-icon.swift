// Generates a native macOS squircle AppIcon (1024px canvas, 824px rounded body + subtle drop shadow).
// Usage: swift scripts/make-icon.swift <output-1024.png>
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift scripts/make-icon.swift <output.png>\n".utf8))
    exit(2)
}

let outPath = CommandLine.arguments[1]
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

let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 24
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.black.setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
shape.addClip()
let topColor = NSColor.systemOrange
let bottomColor = NSColor(calibratedRed: 0.92, green: 0.36, blue: 0.08, alpha: 1.0)
let gradient = NSGradient(starting: topColor, ending: bottomColor)!
gradient.draw(in: rect, angle: -90)

let border = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: radius - 2, yRadius: radius - 2)
border.lineWidth = 4
NSColor.white.withAlphaComponent(0.22).setStroke()
border.stroke()

if let baseSym = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: nil) {
    let cfg = NSImage.SymbolConfiguration(pointSize: 390, weight: .medium)
        .applying(.init(paletteColors: [.white, .white.withAlphaComponent(0.18)]))
    if let sym = baseSym.withSymbolConfiguration(cfg) {
        let size = sym.size
        let origin = NSPoint(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2 - 14
        )
        sym.draw(in: NSRect(origin: origin, size: size))
    }
}

if let sunBase = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil) {
    let cfg = NSImage.SymbolConfiguration(pointSize: 148, weight: .bold)
        .applying(.init(paletteColors: [.white]))
    if let sun = sunBase.withSymbolConfiguration(cfg) {
        let size = sun.size
        let origin = NSPoint(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2 + 12
        )
        sun.draw(in: NSRect(origin: origin, size: size))
    }
}

NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
