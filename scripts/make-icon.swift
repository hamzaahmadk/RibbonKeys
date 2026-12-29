// Draws the app icon. Usage: swift scripts/make-icon.swift <output folder>
// Writes AppIcon.icns and icon.png.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func shadow(_ alpha: CGFloat, blur: CGFloat, drop: CGFloat, scale: CGFloat) {
    let s = NSShadow()
    s.shadowColor = NSColor.black.withAlphaComponent(alpha)
    s.shadowBlurRadius = blur * scale // shadows ignore the drawing scale
    s.shadowOffset = NSSize(width: 0, height: -drop * scale)
    s.set()
}

func fill(_ rect: NSRect, radius: CGFloat, _ top: Int, _ bottom: Int) {
    NSGradient(starting: color(bottom), ending: color(top))!
        .draw(in: NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius), angle: 90)
}

/// Casts a shadow from a solid shape; the gradient is drawn over it.
func cast(_ rect: NSRect, radius: CGFloat, _ base: Int, _ alpha: CGFloat, blur: CGFloat, drop: CGFloat, scale: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    shadow(alpha, blur: blur, drop: drop, scale: scale)
    color(base).setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    // Background, on Apple's 824-point icon grid.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    cast(tile, radius: 186, 0x1D2B64, 0.3, blur: 24, drop: 10, scale: scale)
    fill(tile, radius: 186, 0x4F7CFF, 0x4327B8)

    // Keycap: a darker side with the lighter top face above it.
    let side = NSRect(x: 232, y: 236, width: 560, height: 560)
    cast(side, radius: 124, 0xAEB8D6, 0.35, blur: 44, drop: 22, scale: scale)
    fill(side, radius: 124, 0xD5DCF0, 0x9FABCF)
    let face = NSRect(x: 260, y: 296, width: 504, height: 484)
    fill(face, radius: 100, 0xFFFFFF, 0xEDF1FB)

    // Option symbol.
    let symbol = NSBezierPath()
    symbol.move(to: NSPoint(x: 366, y: 636))
    symbol.line(to: NSPoint(x: 448, y: 636))
    symbol.line(to: NSPoint(x: 566, y: 440))
    symbol.line(to: NSPoint(x: 658, y: 440))
    symbol.move(to: NSPoint(x: 566, y: 636))
    symbol.line(to: NSPoint(x: 658, y: 636))
    symbol.lineWidth = 50
    symbol.lineCapStyle = .round
    symbol.lineJoinStyle = .round
    color(0x2B2F6B).setStroke()
    symbol.stroke()

    // KeyTip badge.
    let badge = NSRect(x: 612, y: 176, width: 236, height: 236)
    cast(badge, radius: 64, 0xFF9F1C, 0.4, blur: 30, drop: 12, scale: scale)
    fill(badge, radius: 64, 0xFFC145, 0xFF8A1F)
    let letter = NSBezierPath()
    letter.move(to: NSPoint(x: 696, y: 232))
    letter.line(to: NSPoint(x: 696, y: 354))
    letter.line(to: NSPoint(x: 776, y: 354))
    letter.move(to: NSPoint(x: 696, y: 294))
    letter.line(to: NSPoint(x: 762, y: 294))
    letter.lineWidth = 34
    letter.lineCapStyle = .round
    letter.lineJoinStyle = .round
    color(0x3A2200).setStroke()
    letter.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = out.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try draw(256).write(to: out.appendingPathComponent("icon.png"))
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", out.appendingPathComponent("AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
