// Erzeugt Resources/AppIcon.icns: Schreibtischlampe, deren Lichtkegel auf „</>“ fällt – auf nachtblauem Grund.
// Raster der macOS-Symbole: Fläche 824 von 1024 Punkten (Squircle), Schatten darunter.
// Aufruf:  swift tools/Erzeuge-Icon.swift              → Resources/AppIcon.icns
//          swift tools/Erzeuge-Icon.swift png 1024 x.png → nur ein PNG (Vorschau)
import AppKit

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Squircle (Superellipse) wie die Form der macOS-Symbole
func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2
    for i in 0...360 {
        let t = CGFloat(i) * .pi / 180
        let c = cos(t), s = sin(t)
        let x = r.midX + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = r.midY + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func linear(_ ctx: CGContext, _ colors: [CGColor], _ locs: [CGFloat], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func radial(_ ctx: CGContext, _ colors: [CGColor], _ locs: [CGFloat], center: CGPoint, radius: CGFloat) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locs)!
    ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// full: fertiges Symbol mit Form und Schatten (.icns)
/// background / foreground: randlose Ebenen für Icon Composer (.icon), die Form setzt macOS selbst
enum Part { case full, background, foreground }

func draw(size s: CGFloat, part: Part = .full) -> NSBitmapImageRep {
    let px = Int(s)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setShouldAntialias(true)
    ctx.scaleBy(x: s / 1024, y: s / 1024)     // ab hier: 1024er-Koordinaten, y nach oben

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(body)
    let full = part == .full
    let bg = part != .foreground, fg = part != .background
    if !full {
        // Ebenen füllen die ganze Fläche: die 824er-Fläche auf 1024 vergrößern
        ctx.scaleBy(x: 1024 / 824, y: 1024 / 824)
        ctx.translateBy(x: -100, y: -100)
    }

    if full {
    // Schatten unter dem Symbol
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: rgb(0x000000, 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(rgb(0x14203A))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    }

    let deskY: CGFloat = 250
    if bg {
    // Nachthimmel
    linear(ctx, [rgb(0x2B3F6B), rgb(0x1A2747), rgb(0x0F172C)], [0, 0.55, 1],
           from: CGPoint(x: 0, y: body.maxY), to: CGPoint(x: 0, y: body.minY))
    // ein paar Sterne
    for (x, y, r, a) in [(760.0, 820.0, 7.0, 0.9), (842.0, 728.0, 4.5, 0.7), (690.0, 872.0, 4.0, 0.6),
                         (205.0, 846.0, 4.5, 0.55), (865.0, 860.0, 3.5, 0.5)] {
        ctx.setFillColor(rgb(0xFFFFFF, a))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    // Tisch
    ctx.setFillColor(rgb(0x0A1022, 0.55))
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: deskY))
    }
    if fg {

    // Geometrie der Lampe
    let base = CGPoint(x: 280, y: deskY + 30)
    let elbow = CGPoint(x: 380, y: 570)
    let joint = CGPoint(x: 540, y: 715)
    let angle: CGFloat = -76 * .pi / 180                      // Blickrichtung des Schirms
    let d = CGPoint(x: cos(angle), y: sin(angle))
    let n = CGPoint(x: -d.y, y: d.x)
    func at(_ o: CGPoint, _ along: CGFloat, _ across: CGFloat) -> CGPoint {
        CGPoint(x: o.x + d.x * along + n.x * across, y: o.y + d.y * along + n.y * across)
    }
    let mouth = at(joint, 175, 0)                            // Öffnung des Schirms
    let half: CGFloat = 108

    // Lichtkegel
    func ray(_ from: CGPoint, _ rot: CGFloat) -> CGPoint {
        let a = angle + rot
        let t = (from.y - deskY) / -sin(a)
        return CGPoint(x: from.x + cos(a) * t, y: deskY)
    }
    let l1 = at(joint, 175, half), l2 = at(joint, 175, -half)
    let f1 = ray(l1, 0.20), f2 = ray(l2, -0.20)
    let cone = CGMutablePath()
    cone.addLines(between: [l1, f1, f2, l2])
    cone.closeSubpath()
    ctx.saveGState()
    ctx.addPath(cone)
    ctx.clip()
    linear(ctx, [rgb(0xFFEDB5, 0.75), rgb(0xFFE08A, 0.55), rgb(0xFFD36B, 0.45)], [0, 0.6, 1],
           from: mouth, to: CGPoint(x: (f1.x + f2.x) / 2, y: deskY))
    ctx.restoreGState()

    // Lichtfleck auf dem Tisch
    let pool = CGPoint(x: (f1.x + f2.x) / 2, y: deskY)
    let poolW = abs(f2.x - f1.x) + 260
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: 1024, height: deskY))
    ctx.translateBy(x: pool.x, y: pool.y)
    ctx.scaleBy(x: 1, y: 0.5)
    radial(ctx, [rgb(0xFFF8E2, 1), rgb(0xFFEBA8, 0.97), rgb(0xFFD36B, 0.6), rgb(0xFFC24D, 0)], [0, 0.5, 0.75, 1],
           center: .zero, radius: poolW / 2)
    ctx.restoreGState()

    // „</>“ schwebt im Licht über dem Tisch, mit weichem Schatten auf dem Lichtfleck
    // Breite des Kegels auf Höhe der Zeichen → Mitte und Maßstab so, dass „</>“ ganz im Licht liegt
    let cy = deskY + 118
    func edgeX(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x + (b.x - a.x) * (cy - a.y) / (b.y - a.y) }
    let left = min(edgeX(l1, f1), edgeX(l2, f2)), right = max(edgeX(l1, f1), edgeX(l2, f2))
    let cx = (left + right) / 2
    let g = min(1, (right - left) / 2 * 0.78 / (122 + 14))   // 122 = halbe Breite, 14 = halbe Strichstärke
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: 1024, height: deskY))
    ctx.translateBy(x: cx, y: deskY - 34)
    ctx.scaleBy(x: 1, y: 0.22)
    radial(ctx, [rgb(0x6B4A12, 0.45), rgb(0x6B4A12, 0)], [0, 1], center: .zero, radius: 150 * g)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 26, color: rgb(0xFFF1C2, 0.9))
    ctx.setStrokeColor(rgb(0x1A2747, 1))
    ctx.setLineWidth(28 * g)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let code = CGMutablePath()
    func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + x * g, y: cy + y * g) }
    code.addLines(between: [q(-72, 42), q(-122, 0), q(-72, -42)])
    code.addLines(between: [q(72, 42), q(122, 0), q(72, -42)])
    code.addLines(between: [q(24, 54), q(-24, -54)])
    ctx.addPath(code)
    ctx.strokePath()
    ctx.restoreGState()

    // Lampe: Fuß, Arme, Gelenke, Schirm (orange, mit Schattierung)
    let orangeLight = rgb(0xFFA94D), orange = rgb(0xF27B1F), orangeDark = rgb(0xB8520E)

    func arm(_ a: CGPoint, _ b: CGPoint) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineWidth(38)
        ctx.setStrokeColor(orangeDark)
        ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
        ctx.setLineWidth(24)
        ctx.setStrokeColor(orange)
        ctx.move(to: CGPoint(x: a.x - 4, y: a.y + 4)); ctx.addLine(to: CGPoint(x: b.x - 4, y: b.y + 4)); ctx.strokePath()
        ctx.setLineWidth(8)
        ctx.setStrokeColor(orangeLight)
        ctx.move(to: CGPoint(x: a.x - 9, y: a.y + 9)); ctx.addLine(to: CGPoint(x: b.x - 9, y: b.y + 9)); ctx.strokePath()
        ctx.restoreGState()
    }
    func knob(_ p: CGPoint, _ r: CGFloat) {
        ctx.saveGState()
        let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        ctx.addEllipse(in: rect)
        ctx.clip()
        radial(ctx, [rgb(0xFFD3A0), orange, orangeDark], [0, 0.5, 1],
               center: CGPoint(x: p.x - r * 0.35, y: p.y + r * 0.35), radius: r * 1.5)
        ctx.restoreGState()
    }

    // Fuß
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x000000, 0.45))
    let foot = CGMutablePath()
    foot.move(to: CGPoint(x: base.x - 125, y: deskY))
    foot.addCurve(to: CGPoint(x: base.x + 125, y: deskY),
                  control1: CGPoint(x: base.x - 110, y: deskY + 78), control2: CGPoint(x: base.x + 110, y: deskY + 78))
    foot.closeSubpath()
    ctx.addPath(foot)
    ctx.setFillColor(orange)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(foot)
    ctx.clip()
    linear(ctx, [orangeLight, orange, orangeDark], [0, 0.45, 1],
           from: CGPoint(x: base.x - 80, y: deskY + 60), to: CGPoint(x: base.x + 90, y: deskY))
    ctx.restoreGState()

    arm(base, elbow)
    arm(elbow, joint)
    knob(base, 30)
    knob(elbow, 28)

    // Glühbirne (leuchtet aus der Öffnung)
    ctx.saveGState()
    ctx.translateBy(x: mouth.x, y: mouth.y)
    ctx.rotate(by: angle + .pi / 2)
    radial(ctx, [rgb(0xFFFFFF, 1), rgb(0xFFF1B8, 0.9), rgb(0xFFD36B, 0)], [0, 0.35, 1], center: .zero, radius: 150)
    ctx.restoreGState()

    // Schirm
    let shade = CGMutablePath()
    shade.move(to: at(joint, -10, 34))
    shade.addLine(to: at(joint, 60, 46))
    shade.addCurve(to: at(joint, 178, half + 6), control1: at(joint, 110, 60), control2: at(joint, 160, half - 10))
    shade.addLine(to: at(joint, 178, -half - 6))
    shade.addCurve(to: at(joint, 60, -46), control1: at(joint, 160, -half + 10), control2: at(joint, 110, -60))
    shade.addLine(to: at(joint, -10, -34))
    shade.addCurve(to: at(joint, -10, 34), control1: at(joint, -50, -30), control2: at(joint, -50, 30))
    shade.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x000000, 0.4))
    ctx.addPath(shade)
    ctx.setFillColor(orange)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shade)
    ctx.clip()
    linear(ctx, [rgb(0xFFC88A), orangeLight, orange, orangeDark], [0, 0.25, 0.6, 1],
           from: at(joint, 60, -90), to: at(joint, 60, 110))
    ctx.restoreGState()
    // Rand der Öffnung
    ctx.saveGState()
    ctx.setStrokeColor(rgb(0xFFF4D0, 0.95))
    ctx.setLineWidth(10)
    ctx.setLineCap(.round)
    ctx.move(to: at(joint, 178, half + 4)); ctx.addLine(to: at(joint, 178, -half - 4))
    ctx.strokePath()
    ctx.restoreGState()
    knob(joint, 24)

    }

    if full {
    // Glanz oben auf der Fläche
    do {
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        linear(ctx, [rgb(0xFFFFFF, 0.10), rgb(0xFFFFFF, 0)], [0, 1],
               from: CGPoint(x: 0, y: body.maxY), to: CGPoint(x: 0, y: body.midY))
        ctx.restoreGState()
    }
    ctx.restoreGState()   // Clip

    // feine helle Kante
    ctx.addPath(shape)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.14))
    ctx.setLineWidth(4)
    ctx.strokePath()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func writePNG(_ size: Int, _ url: URL, part: Part = .full) throws {
    try draw(size: CGFloat(size), part: part).representation(using: .png, properties: [:])!.write(to: url)
}

let fm = FileManager.default
let args = CommandLine.arguments
if args.count == 4, args[1] == "png", let size = Int(args[2]) {
    try writePNG(size, URL(fileURLWithPath: args[3]))
    exit(0)
}

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = fm.temporaryDirectory.appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: set)
try fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try writePNG(base, set.appendingPathComponent("icon_\(base)x\(base).png"))
    try writePNG(base * 2, set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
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

// Icon-Composer-Datei für macOS 26 (Liquid Glass): zwei Ebenen, die build.sh mit actool übersetzt
let icon = here.appendingPathComponent("Resources/AppIcon.icon")
try? fm.removeItem(at: icon)
try fm.createDirectory(at: icon.appendingPathComponent("Assets"), withIntermediateDirectories: true)
try writePNG(1024, icon.appendingPathComponent("Assets/Hintergrund.png"), part: .background)
try writePNG(1024, icon.appendingPathComponent("Assets/Lampe.png"), part: .foreground)
let json = """
{
  "fill" : {
    "solid" : "srgb:0.10196,0.15294,0.27843,1.00000"
  },
  "groups" : [
    {
      "layers" : [
        { "image-name" : "Lampe.png", "name" : "Lampe", "glass" : false }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0.5 }
    },
    {
      "layers" : [
        { "image-name" : "Hintergrund.png", "name" : "Hintergrund", "glass" : false }
      ],
      "shadow" : { "kind" : "none", "opacity" : 0 },
      "translucency" : { "enabled" : false, "value" : 0.5 }
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}
"""
try json.write(to: icon.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
print("Icon-Composer-Datei geschrieben: \(icon.path)")
