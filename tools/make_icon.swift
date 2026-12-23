// Draws the app icon: a bill with a green check, in the Useful AI Lab's colors (usefulailab.org's paper, ink and accent).
//   swift tools/make_icon.swift   → BillChecker/Assets.xcassets/AppIcon.appiconset/AppIcon.png (1024 × 1024, opaque)
// App Store icons must have no alpha channel, so the context has none (noneSkipLast).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let paper = rgb(0xF6F4EE), card = rgb(0xFFFDF8), ink = rgb(0x1B1B18), line = rgb(0xDEDAD0), muted = rgb(0x8A8578), accent = rgb(0x2F6B3A)

let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// CoreGraphics has its origin at the bottom left; flip so y grows downward like the design.
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)

ctx.setFillColor(paper); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// The bill: a sheet with a torn (zigzag) bottom edge, slightly shadowed.
let sheet = CGRect(x: 232, y: 150, width: 560, height: 700)
func sheetPath(offset: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let r = sheet.offsetBy(dx: 0, dy: offset)
    p.move(to: CGPoint(x: r.minX, y: r.minY + 36))
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: 36)
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: 36)
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    let teeth = 8, w = r.width / CGFloat(teeth)
    for i in 0..<teeth {
        let x = r.maxX - CGFloat(i) * w
        p.addLine(to: CGPoint(x: x - w / 2, y: r.maxY - 34))
        p.addLine(to: CGPoint(x: x - w, y: r.maxY))
    }
    p.closeSubpath()
    return p
}
ctx.setFillColor(line); ctx.addPath(sheetPath(offset: 14)); ctx.fillPath()
ctx.setFillColor(card); ctx.addPath(sheetPath(offset: 0)); ctx.fillPath()
ctx.setStrokeColor(line); ctx.setLineWidth(6); ctx.addPath(sheetPath(offset: 0)); ctx.strokePath()

// Header bar and line items (a description and an amount on each row).
ctx.setFillColor(ink)
ctx.addPath(CGPath(roundedRect: CGRect(x: 300, y: 230, width: 250, height: 44), cornerWidth: 22, cornerHeight: 22, transform: nil)); ctx.fillPath()
ctx.setFillColor(muted)
for (i, desc) in [230, 190, 260, 170].enumerated() {
    let y = CGFloat(350 + i * 82)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 300, y: y, width: CGFloat(desc), height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 620, y: y, width: 104, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
}
ctx.fillPath()

// The check badge, overlapping the bill's lower right corner.
let center = CGPoint(x: 726, y: 726), radius: CGFloat = 170
ctx.setFillColor(paper); ctx.fillEllipse(in: CGRect(x: center.x - radius - 22, y: center.y - radius - 22, width: (radius + 22) * 2, height: (radius + 22) * 2))
ctx.setFillColor(accent); ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
ctx.setStrokeColor(card); ctx.setLineWidth(46); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: center.x - 78, y: center.y + 4))
ctx.addLine(to: CGPoint(x: center.x - 20, y: center.y + 64))
ctx.addLine(to: CGPoint(x: center.x + 84, y: center.y - 62))
ctx.strokePath()

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
              : "BillChecker/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest), "could not write \(out.path)")
print("wrote \(out.path)")
