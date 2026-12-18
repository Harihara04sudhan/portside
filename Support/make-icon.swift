// Draws the app icon: swift Support/make-icon.swift Support/AppIcon.iconset
// then: iconutil -c icns Support/AppIcon.iconset -o Support/AppIcon.icns
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = size * 0.1
    let tile = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(colors: [NSColor(red: 0.07, green: 0.11, blue: 0.16, alpha: 1), NSColor(red: 0.03, green: 0.05, blue: 0.08, alpha: 1)])!
        .draw(in: shape, angle: -90)

    // A harbour of ports: a row of slots, one lit amber for the one that is open to the world.
    let slots = 4
    let slotW = tile.width * 0.13
    let gap = tile.width * 0.06
    let total = CGFloat(slots) * slotW + CGFloat(slots - 1) * gap
    let x0 = tile.midX - total / 2
    for index in 0..<slots {
        let height = tile.height * (index == 2 ? 0.46 : 0.30)
        let rect = NSRect(x: x0 + CGFloat(index) * (slotW + gap), y: tile.minY + tile.height * 0.24, width: slotW, height: height)
        let slot = NSBezierPath(roundedRect: rect, xRadius: slotW * 0.3, yRadius: slotW * 0.3)
        (index == 2 ? NSColor(red: 1.0, green: 0.66, blue: 0.18, alpha: 1) : NSColor(white: 0.86, alpha: 0.9)).setFill()
        slot.fill()
    }
    // Waves from the lit slot.
    let lit = x0 + 2 * (slotW + gap) + slotW / 2
    let top = tile.minY + tile.height * 0.24 + tile.height * 0.46
    NSColor(red: 1.0, green: 0.66, blue: 0.18, alpha: 0.85).setStroke()
    for ring in 1...2 {
        let radius = tile.width * (0.07 + 0.075 * CGFloat(ring))
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: lit, y: top), radius: radius, startAngle: 35, endAngle: 145)
        arc.lineWidth = tile.width * 0.035
        arc.lineCapStyle = .round
        arc.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(pixels).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
print("wrote \(out)")
