// Erzeugt Resources/AppIcon.icns: warmes, abgerundetes Quadrat mit weißer Schreibtischlampe (SF Symbol „lamp.desk.fill“).
// Aufruf:  swift tools/Erzeuge-Icon.swift
import AppKit

func draw(size s: CGFloat) -> NSBitmapImageRep {
    let px = Int(s)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let k = s / 1024
    let body = CGRect(x: 100 * k, y: 108 * k, width: 824 * k, height: 824 * k)
    let path = CGPath(roundedRect: body, cornerWidth: 185 * k, cornerHeight: 185 * k, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k,
                  color: NSColor.black.withAlphaComponent(0.30).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(NSColor(srgbRed: 0.93, green: 0.45, blue: 0.10, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let colors = [NSColor(srgbRed: 1.00, green: 0.70, blue: 0.25, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.95, green: 0.50, blue: 0.12, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.80, green: 0.30, blue: 0.08, alpha: 1).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    ctx.restoreGState()

    let cfg = NSImage.SymbolConfiguration(pointSize: 470 * k, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let sym = NSImage(systemSymbolName: "lamp.desk.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = sym.size
        let r = CGRect(x: body.midX - sz.width / 2, y: body.midY - sz.height / 2, width: sz.width, height: sz.height)
        ctx.setShadow(offset: CGSize(width: 0, height: -4 * k), blur: 10 * k,
                      color: NSColor.black.withAlphaComponent(0.25).cgColor)
        sym.draw(in: r)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = fm.temporaryDirectory.appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: set)
try fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for (scale, suffix) in [(1, ""), (2, "@2x")] {
        let url = set.appendingPathComponent("icon_\(base)x\(base)\(suffix).png")
        try draw(size: CGFloat(base * scale)).representation(using: .png, properties: [:])!.write(to: url)
    }
}
let out = here.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.path]
try p.run()
p.waitUntilExit()
try? fm.removeItem(at: set)
guard p.terminationStatus == 0 else { fatalError("iconutil fehlgeschlagen") }
print("Symbol geschrieben: \(out.path)")
