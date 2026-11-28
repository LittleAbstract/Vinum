// Draws Vinum's app icon: a bunch of grapes with a vine leaf and tendril on a claret tile.
// Usage: swift scripts/make-icon.swift <out.png>   (1024x1024)
import AppKit

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

let claret = rgb(0x4E1530), cellar = rgb(0x1F0812)  // deep cellar tile, so the grapes stand out
let grapeLight = rgb(0xA0407A), grapeDark = rgb(0x3A0F35), grapeRim = rgb(0x24081F)
let woody = rgb(0x6B4A2B), woodyLight = rgb(0x8A6238)
let leafLight = rgb(0x5FAE93), leafDark = rgb(0x2F5D50), vein = rgb(0xA8D5C4, 0.6)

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
// A low glow behind the bunch, like light through a cellar window.
ctx.drawRadialGradient(gradient([rgb(0xC0587E, 0.35), rgb(0xB0456A, 0)]),
                       startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 470), endRadius: 380, options: [])
ctx.restoreGState()

// ---- Grape cluster -------------------------------------------------------------------------
// Inverted-triangle bunch: rows of 5,4,3,3,2,1 grapes, drawn back (top) to front (bottom).
let r = 54.0, step = 88.0, rowStep = 70.0
let rows = [5, 4, 3, 3, 2, 1]
let top = 462.0
var grapes: [CGPoint] = []
for (i, n) in rows.enumerated() {
    for j in 0..<n {
        // Tiny deterministic wobble so the bunch doesn't look machine-gridded.
        let wob = CGFloat(((i * 7 + j * 13) % 5) - 2) * 2.5
        grapes.append(CGPoint(x: 512 + (CGFloat(j) - CGFloat(n - 1) / 2) * step + wob,
                              y: top + CGFloat(i) * rowStep - wob))
    }
}

// Soft shadow pooled under the whole cluster.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 22), blur: 34, color: rgb(0x000000, 0.5))
ctx.setFillColor(grapeDark)
for g in grapes { ctx.fillEllipse(in: CGRect(x: g.x - r, y: g.y - r, width: r * 2, height: r * 2)) }
ctx.restoreGState()

for g in grapes {
    let rect = CGRect(x: g.x - r, y: g.y - r, width: r * 2, height: r * 2)
    // A dark halo under each berry separates it from its neighbours.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: rgb(0x14040F, 0.7))
    ctx.setFillColor(grapeDark); ctx.fillEllipse(in: rect)
    ctx.restoreGState()
    // Body: light source top-left.
    ctx.saveGState()
    ctx.addEllipse(in: rect); ctx.clip()
    let light = CGPoint(x: g.x - r * 0.35, y: g.y - r * 0.4)
    ctx.drawRadialGradient(gradient([grapeLight, grapeDark]), startCenter: light, startRadius: 0,
                           endCenter: light, endRadius: r * 1.55, options: [.drawsAfterEndLocation])
    ctx.restoreGState()
    ctx.setStrokeColor(grapeRim); ctx.setLineWidth(2.5); ctx.strokeEllipse(in: rect.insetBy(dx: 1, dy: 1))
    // Soft highlight.
    ctx.saveGState()
    ctx.translateBy(x: g.x - r * 0.38, y: g.y - r * 0.42)
    ctx.rotate(by: -0.6)
    ctx.drawRadialGradient(gradient([rgb(0xFFFFFF, 0.5), rgb(0xFFFFFF, 0)]), startCenter: .zero, startRadius: 0,
                           endCenter: .zero, endRadius: r * 0.3, options: [])
    ctx.restoreGState()
}

// ---- Vine leaf: five lobes, upper-left of the stem (drawn first so the stem tip overlaps its base) ------------------------------------------
let leafBase = CGPoint(x: 548, y: 300), leafLen = 235.0, leafTilt = -1.3 // radians from straight up
func polar(_ ang: CGFloat, _ rad: CGFloat) -> CGPoint {   // 0 = up, positive = clockwise
    CGPoint(x: sin(ang) * rad, y: -cos(ang) * rad)
}
let lobeAngles: [CGFloat] = [-1.55, -0.8, 0, 0.8, 1.55]
let lobeLens: [CGFloat] = [0.62, 0.9, 1.0, 0.9, 0.62]
let leaf = CGMutablePath()
var veins: [CGPoint] = []
leaf.move(to: polar(lobeAngles[0] - 0.5, leafLen * 0.3))
for (k, ang) in lobeAngles.enumerated() {
    let len = leafLen * lobeLens[k]
    let nextAng = k + 1 < lobeAngles.count ? (ang + lobeAngles[k + 1]) / 2 : ang + 0.5
    let prevAng = k > 0 ? (ang + lobeAngles[k - 1]) / 2 : ang - 0.5
    let sinusR = k + 1 < lobeAngles.count ? leafLen * 0.34 : leafLen * 0.3
    leaf.addCurve(to: polar(nextAng, sinusR),
                  control1: polar(ang - (ang - prevAng) * 0.9, len * 1.12),
                  control2: polar(ang + (nextAng - ang) * 0.9, len * 1.12))
    veins.append(polar(ang, len * 0.86))
}
leaf.closeSubpath()
ctx.saveGState()
ctx.translateBy(x: leafBase.x, y: leafBase.y); ctx.rotate(by: leafTilt)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 16, color: rgb(0x000000, 0.45))
ctx.addPath(leaf); ctx.setFillColor(leafDark); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(leaf); ctx.clip()
ctx.drawLinearGradient(gradient([leafLight, leafDark]), start: polar(0, leafLen), end: .zero, options: [.drawsAfterEndLocation])
ctx.restoreGState()
ctx.addPath(leaf); ctx.setStrokeColor(rgb(0x1E4237)); ctx.setLineWidth(3); ctx.strokePath()
ctx.setStrokeColor(vein); ctx.setLineWidth(6); ctx.setLineCap(.round)
for v in veins { ctx.move(to: .zero); ctx.addLine(to: v); ctx.strokePath() }
ctx.restoreGState()

// ---- Stem ----------------------------------------------------------------------------------
let stemBase = CGPoint(x: 508, y: 440), stemTip = CGPoint(x: 552, y: 292)
let stem = CGMutablePath()
stem.move(to: stemBase)
stem.addCurve(to: stemTip, control1: CGPoint(x: 500, y: 380), control2: CGPoint(x: 528, y: 340))
ctx.saveGState()
ctx.setLineCap(.round)
ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 10, color: rgb(0x000000, 0.45))
ctx.addPath(stem); ctx.setStrokeColor(woody); ctx.setLineWidth(30); ctx.strokePath()
ctx.restoreGState()
ctx.setLineCap(.round)
ctx.addPath(stem); ctx.setStrokeColor(woodyLight); ctx.setLineWidth(7)
ctx.translateBy(x: -6, y: 0); ctx.strokePath(); ctx.translateBy(x: 6, y: 0)

// ---- Tendril: a thin curl off the right of the stem -----------------------------------------
let tendril = CGMutablePath()
let tStart = CGPoint(x: 538, y: 340)
tendril.move(to: tStart)
tendril.addCurve(to: CGPoint(x: 650, y: 296), control1: CGPoint(x: 570, y: 335), control2: CGPoint(x: 620, y: 330))
// Tightening spiral (screen-space, clockwise) around (662, 262).
let sc = CGPoint(x: 662, y: 262)
var a = CGFloat.pi * 0.62
var rad = 36.0
while rad > 4 {
    tendril.addLine(to: CGPoint(x: sc.x + cos(a) * rad, y: sc.y + sin(a) * rad))
    a += 0.2; rad -= 0.55
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 6, color: rgb(0x000000, 0.4))
ctx.addPath(tendril); ctx.setStrokeColor(rgb(0x8FBF7A)); ctx.setLineWidth(9)
ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
