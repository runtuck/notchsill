// Draws Notchsill's app icon: swift tools/make_icon.swift Source/icon.png
// A dusk window with a notch at the top, warm light spilling from it, and three small things standing on the sill.

import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1) // top-left origin

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgb(0x000000, 0.35).cgColor)
rgb(0x2B2350).setFill(); rounded(tile, 185).fill()
ctx.restoreGState()
ctx.saveGState()
rounded(tile, 185).addClip()
NSGradient(colors: [rgb(0xFFB64A), rgb(0xF0803C), rgb(0x8A3F6B), rgb(0x2E2560)], atLocations: [0, 0.30, 0.66, 1], colorSpace: .sRGB)!.draw(in: tile, angle: 90)
// Light under the notch.
NSGradient(colors: [rgb(0xFFF1CF, 0.95), rgb(0xFFD98A, 0.35), rgb(0xFFC15E, 0)], atLocations: [0, 0.45, 1], colorSpace: .sRGB)!
    .draw(fromCenter: CGPoint(x: 512, y: 270), radius: 0, toCenter: CGPoint(x: 512, y: 270), radius: 430, options: [])

// The notch, with its outward curves at the top edge.
let n = NSBezierPath(), f: CGFloat = 34, l: CGFloat = 292, r: CGFloat = 732, t: CGFloat = 100, b: CGFloat = 318, c: CGFloat = 74
n.move(to: CGPoint(x: l - f, y: t))
n.curve(to: CGPoint(x: l, y: t + f), controlPoint1: CGPoint(x: l - f / 2, y: t), controlPoint2: CGPoint(x: l, y: t + f / 2))
n.line(to: CGPoint(x: l, y: b - c))
n.curve(to: CGPoint(x: l + c, y: b), controlPoint1: CGPoint(x: l, y: b - c / 2.2), controlPoint2: CGPoint(x: l + c / 2.2, y: b))
n.line(to: CGPoint(x: r - c, y: b))
n.curve(to: CGPoint(x: r, y: b - c), controlPoint1: CGPoint(x: r - c / 2.2, y: b), controlPoint2: CGPoint(x: r, y: b - c / 2.2))
n.line(to: CGPoint(x: r, y: t + f))
n.curve(to: CGPoint(x: r + f, y: t), controlPoint1: CGPoint(x: r, y: t + f / 2), controlPoint2: CGPoint(x: r + f / 2, y: t))
n.close()
rgb(0x0B0912).setFill(); n.fill()

// The sill.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: rgb(0x120B2A, 0.55).cgColor)
rgb(0xFFF6E6).setFill(); rounded(CGRect(x: 212, y: 700, width: 600, height: 58), 29).fill()
ctx.restoreGState()

// On it: a record, a sheet of paper and a day card.
rgb(0x17122B).setFill(); NSBezierPath(ovalIn: CGRect(x: 262, y: 524, width: 176, height: 176)).fill()
rgb(0xFFB23E).setFill(); NSBezierPath(ovalIn: CGRect(x: 318, y: 580, width: 64, height: 64)).fill()
rgb(0x17122B).setFill(); NSBezierPath(ovalIn: CGRect(x: 341, y: 603, width: 18, height: 18)).fill()
rgb(0xFFFFFF).setFill(); rounded(CGRect(x: 464, y: 500, width: 134, height: 200), 22).fill()
rgb(0xC9BFE0).setFill()
for (y, w) in [(546, 86), (580, 86), (614, 54)] as [(CGFloat, CGFloat)] { rounded(CGRect(x: 488, y: y, width: w, height: 16), 8).fill() }
rgb(0xFFFFFF).setFill(); rounded(CGRect(x: 624, y: 548, width: 150, height: 152), 26).fill()
ctx.saveGState()
rounded(CGRect(x: 624, y: 548, width: 150, height: 152), 26).addClip()
rgb(0xF0553C).setFill(); CGRect(x: 624, y: 548, width: 150, height: 46).fill()
ctx.restoreGState()
rgb(0x2E2560).setFill(); rounded(CGRect(x: 672, y: 620, width: 54, height: 54), 14).fill()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
