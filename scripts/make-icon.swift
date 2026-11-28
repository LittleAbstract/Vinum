// Draws Vinum's app icon: a green glass bottle on a claret tile, with a paper label that carries
// a plain window frame (a Windows program, without borrowing anyone's logo).
// Usage: swift scripts/make-icon.swift <out.png>   (1024x1024)
import AppKit

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

let claret = rgb(0x7A2443), cellar = rgb(0x3E0F22)
let glassDark = rgb(0x1B3F33), glassMid = rgb(0x3F7A68)
let paper = rgb(0xEFE6D2), foilLight = rgb(0xE4C46A), foilDark = rgb(0xA07C2C)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work top-down, like a design canvas.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
}

// Tile: the macOS icon grid's 824pt body, with its soft drop shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0x000000, 0.35))
ctx.addPath(tilePath); ctx.setFillColor(cellar); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.drawLinearGradient(gradient([claret, cellar]), start: CGPoint(x: 0, y: tile.minY),
                       end: CGPoint(x: 0, y: tile.maxY), options: [])
// A low glow behind the bottle, like light through a cellar window.
ctx.drawRadialGradient(gradient([rgb(0xB0456A, 0.45), rgb(0xB0456A, 0)]),
                       startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 470), endRadius: 380, options: [])
ctx.restoreGState()

// Bottle silhouette (Bordeaux shape), symmetric around x = 512.
let cx = 512.0
let neckHalf = 42.0, bodyHalf = 150.0
let neckTop = 168.0, shoulderStart = 350.0, bodyTop = 530.0, bottom = 868.0
let bottle = CGMutablePath()
bottle.move(to: CGPoint(x: cx - neckHalf, y: neckTop))
bottle.addLine(to: CGPoint(x: cx + neckHalf, y: neckTop))
bottle.addLine(to: CGPoint(x: cx + neckHalf, y: shoulderStart))
bottle.addCurve(to: CGPoint(x: cx + bodyHalf, y: bodyTop),
                control1: CGPoint(x: cx + neckHalf, y: shoulderStart + 100),
                control2: CGPoint(x: cx + bodyHalf, y: bodyTop - 95))
bottle.addLine(to: CGPoint(x: cx + bodyHalf, y: bottom - 28))
bottle.addQuadCurve(to: CGPoint(x: cx + bodyHalf - 28, y: bottom), control: CGPoint(x: cx + bodyHalf, y: bottom))
bottle.addLine(to: CGPoint(x: cx - bodyHalf + 28, y: bottom))
bottle.addQuadCurve(to: CGPoint(x: cx - bodyHalf, y: bottom - 28), control: CGPoint(x: cx - bodyHalf, y: bottom))
bottle.addLine(to: CGPoint(x: cx - bodyHalf, y: bodyTop))
bottle.addCurve(to: CGPoint(x: cx - neckHalf, y: shoulderStart),
                control1: CGPoint(x: cx - bodyHalf, y: bodyTop - 95),
                control2: CGPoint(x: cx - neckHalf, y: shoulderStart + 100))
bottle.closeSubpath()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 30, color: rgb(0x000000, 0.45))
ctx.addPath(bottle); ctx.setFillColor(glassDark); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bottle); ctx.clip()
// Round glass: dark edges, lighter middle-left.
ctx.drawLinearGradient(gradient([glassDark, glassMid, glassDark], [0, 0.38, 1]),
                       start: CGPoint(x: cx - bodyHalf, y: 0), end: CGPoint(x: cx + bodyHalf, y: 0), options: [])
// Specular stripe down the left side of the glass.
let shine = CGPath(roundedRect: CGRect(x: cx - bodyHalf + 34, y: bodyTop + 10, width: 18, height: 300),
                   cornerWidth: 9, cornerHeight: 9, transform: nil)
ctx.addPath(shine); ctx.setFillColor(rgb(0xFFFFFF, 0.22)); ctx.fillPath()
ctx.restoreGState()

// Foil capsule over the neck.
let capsule = CGPath(roundedRect: CGRect(x: cx - neckHalf - 6, y: neckTop - 14, width: (neckHalf + 6) * 2, height: 132),
                     cornerWidth: 14, cornerHeight: 14, transform: nil)
ctx.saveGState()
ctx.addPath(capsule); ctx.clip()
ctx.drawLinearGradient(gradient([foilDark, foilLight, foilDark], [0, 0.4, 1]),
                       start: CGPoint(x: cx - neckHalf, y: 0), end: CGPoint(x: cx + neckHalf, y: 0), options: [])
ctx.setFillColor(rgb(0x000000, 0.18))
ctx.fill(CGRect(x: cx - neckHalf - 6, y: neckTop + 100, width: (neckHalf + 6) * 2, height: 8))
ctx.restoreGState()

// Paper label with a gold inner rule.
let label = CGRect(x: cx - bodyHalf + 22, y: 600, width: (bodyHalf - 22) * 2, height: 200)
ctx.addPath(CGPath(roundedRect: label, cornerWidth: 12, cornerHeight: 12, transform: nil))
ctx.setFillColor(paper); ctx.fillPath()
ctx.addPath(CGPath(roundedRect: label.insetBy(dx: 12, dy: 12), cornerWidth: 6, cornerHeight: 6, transform: nil))
ctx.setStrokeColor(foilDark); ctx.setLineWidth(5); ctx.strokePath()

// The window frame on the label: outline, filled title bar.
let window = CGRect(x: cx - 70, y: label.midY - 48, width: 140, height: 96)
ctx.addPath(CGPath(roundedRect: window, cornerWidth: 10, cornerHeight: 10, transform: nil))
ctx.setStrokeColor(cellar); ctx.setLineWidth(11); ctx.strokePath()
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: window, cornerWidth: 10, cornerHeight: 10, transform: nil)); ctx.clip()
ctx.setFillColor(cellar); ctx.fill(CGRect(x: window.minX, y: window.minY, width: window.width, height: 30))
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
