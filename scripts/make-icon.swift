// Regenerates Resources/AppIcon.icns. Usage: swift scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: 824/1024 body with ~18.5% corner radius.
    let body = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let shape = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = s * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [NSColor(red: 0.36, green: 0.42, blue: 1.0, alpha: 1),
                        NSColor(red: 0.62, green: 0.30, blue: 0.95, alpha: 1)])!
        .draw(in: body, angle: -60)

    // The notch, hanging from the top edge.
    let nw = s * 0.40, nh = s * 0.105
    let notch = NSBezierPath()
    let nx = body.midX - nw / 2, top = body.maxY, r = nh * 0.55
    notch.move(to: NSPoint(x: nx, y: top))
    notch.line(to: NSPoint(x: nx, y: top - nh + r))
    notch.curve(to: NSPoint(x: nx + r, y: top - nh), controlPoint1: NSPoint(x: nx, y: top - nh), controlPoint2: NSPoint(x: nx, y: top - nh))
    notch.line(to: NSPoint(x: nx + nw - r, y: top - nh))
    notch.curve(to: NSPoint(x: nx + nw, y: top - nh + r), controlPoint1: NSPoint(x: nx + nw, y: top - nh), controlPoint2: NSPoint(x: nx + nw, y: top - nh))
    notch.line(to: NSPoint(x: nx + nw, y: top))
    notch.close()
    NSColor.black.setFill()
    notch.fill()

    // Arrow tossed up into the notch.
    let cx = body.midX
    let arrow = NSBezierPath()
    arrow.lineWidth = s * 0.062
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: cx, y: body.minY + s * 0.30))
    arrow.line(to: NSPoint(x: cx, y: body.minY + s * 0.60))
    arrow.move(to: NSPoint(x: cx - s * 0.105, y: body.minY + s * 0.495))
    arrow.line(to: NSPoint(x: cx, y: body.minY + s * 0.60))
    arrow.line(to: NSPoint(x: cx + s * 0.105, y: body.minY + s * 0.495))
    NSColor.white.setStroke()
    arrow.stroke()

    // Tray the file leaves from.
    let tray = NSBezierPath()
    tray.lineWidth = s * 0.062
    tray.lineCapStyle = .round
    tray.lineJoinStyle = .round
    let ty = body.minY + s * 0.17, tw = s * 0.20
    tray.move(to: NSPoint(x: cx - tw, y: ty + s * 0.10))
    tray.line(to: NSPoint(x: cx - tw, y: ty))
    tray.line(to: NSPoint(x: cx + tw, y: ty))
    tray.line(to: NSPoint(x: cx + tw, y: ty + s * 0.10))
    NSColor.white.withAlphaComponent(0.92).setStroke()
    tray.stroke()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try p.run()
p.waitUntilExit()
try render(512).write(to: URL(fileURLWithPath: "docs/icon.png"))
print(p.terminationStatus == 0 ? "wrote Resources/AppIcon.icns" : "iconutil failed")
