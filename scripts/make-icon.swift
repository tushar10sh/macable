// Draws the Macable app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import AppKit

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Work in a 1024 canvas with a top-left origin.
    ctx.scaleBy(x: size / 1024, y: size / 1024)
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)
    let space = CGColorSpaceCreateDeviceRGB()
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }

    // Body: macOS icon grid (824 pt square, 100 pt inset) with soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(bodyPath); ctx.setFillColor(rgb(30, 60, 140)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath); ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [rgb(64, 120, 255), rgb(24, 64, 196), rgb(14, 30, 110)] as CFArray,
                        locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 300, y: 100), end: CGPoint(x: 724, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Subtle top sheen
    let sheen = CGGradient(colorsSpace: space, colors: [rgb(255, 255, 255, 0.18), rgb(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 520), options: [])

    // Cable: S-curve from the plug down and out of the bottom edge.
    let cable = CGMutablePath()
    cable.move(to: CGPoint(x: 512, y: 600))
    cable.addCurve(to: CGPoint(x: 330, y: 960), control1: CGPoint(x: 512, y: 780), control2: CGPoint(x: 330, y: 760))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0, 0, 30, 0.45))
    ctx.addPath(cable); ctx.setLineWidth(84); ctx.setLineCap(.round); ctx.setStrokeColor(rgb(245, 247, 252)); ctx.strokePath()
    ctx.restoreGState()

    // Strain relief
    let relief = CGPath(roundedRect: CGRect(x: 462, y: 560, width: 100, height: 90), cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.addPath(relief); ctx.setFillColor(rgb(225, 230, 240)); ctx.fillPath()

    // Plug housing
    let housing = CGRect(x: 402, y: 330, width: 220, height: 260)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 22, color: rgb(0, 0, 30, 0.45))
    ctx.addPath(CGPath(roundedRect: housing, cornerWidth: 48, cornerHeight: 48, transform: nil))
    ctx.setFillColor(rgb(250, 251, 254)); ctx.fillPath()
    ctx.restoreGState()
    // Housing shading
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: housing, cornerWidth: 48, cornerHeight: 48, transform: nil)); ctx.clip()
    let shade = CGGradient(colorsSpace: space, colors: [rgb(255, 255, 255, 0), rgb(150, 165, 200, 0.35)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(shade, start: CGPoint(x: 402, y: 0), end: CGPoint(x: 622, y: 0), options: [])
    ctx.restoreGState()

    // Metal USB-C tip
    let tip = CGRect(x: 432, y: 196, width: 160, height: 146)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: tip, cornerWidth: 30, cornerHeight: 30, transform: nil)); ctx.clip()
    let metal = CGGradient(colorsSpace: space, colors: [rgb(150, 160, 178), rgb(236, 240, 246), rgb(170, 180, 198)] as CFArray,
                           locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(metal, start: CGPoint(x: 432, y: 0), end: CGPoint(x: 592, y: 0), options: [])
    ctx.restoreGState()
    // Contact slot
    ctx.addPath(CGPath(roundedRect: CGRect(x: 470, y: 226, width: 84, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.setFillColor(rgb(40, 48, 70)); ctx.fillPath()

    // Diagnostic badge: green check in a ring, top right.
    let badgeCenter = CGPoint(x: 726, y: 300)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0, 0, 30, 0.45))
    ctx.addEllipse(in: CGRect(x: badgeCenter.x - 92, y: badgeCenter.y - 92, width: 184, height: 184))
    ctx.setFillColor(rgb(52, 199, 89)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addEllipse(in: CGRect(x: badgeCenter.x - 92, y: badgeCenter.y - 92, width: 184, height: 184))
    ctx.setStrokeColor(rgb(255, 255, 255, 0.9)); ctx.setLineWidth(10); ctx.strokePath()
    let check = CGMutablePath()
    check.move(to: CGPoint(x: badgeCenter.x - 44, y: badgeCenter.y + 2))
    check.addLine(to: CGPoint(x: badgeCenter.x - 12, y: badgeCenter.y + 34))
    check.addLine(to: CGPoint(x: badgeCenter.x + 46, y: badgeCenter.y - 32))
    ctx.addPath(check); ctx.setLineWidth(26); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setStrokeColor(rgb(255, 255, 255)); ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = drawIcon(size: CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try data.write(to: iconset.appendingPathComponent(name))
    }
}
try fm.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
try drawIcon(size: 1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and Resources/AppIcon.png" : "iconutil failed")
