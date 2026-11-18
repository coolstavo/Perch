// Draws Perch's app icon (a little bird perched under a notch) and writes a 1024px PNG.
// Usage: swift Tools/make-icon.swift docs/icon.png
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let rgb = CGColorSpaceCreateDeviceRGB()

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(red: r, green: g, blue: b, alpha: a).cgColor
}

/// An ellipse centred on a point and tilted by some degrees.
func ellipse(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat, tilt: CGFloat = 0) -> CGPath {
    var t = CGAffineTransform(translationX: cx, y: cy).rotated(by: tilt * .pi / 180)
    return CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: &t)
}

func fill(_ path: CGPath, _ c: CGColor) { ctx.addPath(path); ctx.setFillColor(c); ctx.fillPath() }

func gradientFill(_ path: CGPath, top: CGColor, bottom: CGColor, from: CGFloat, to: CGFloat) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: rgb, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 512, y: from), end: CGPoint(x: 512, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// MARK: Tile: macOS-style rounded square with a dusk gradient

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.35))
fill(squircle, color(0, 0, 0))
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
let sky = CGGradient(colorsSpace: rgb,
                     colors: [color(0.11, 0.09, 0.28), color(0.50, 0.21, 0.46), color(1.00, 0.56, 0.27)] as CFArray,
                     locations: [0, 0.55, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// A soft sun behind the bird.
let sun = CGGradient(colorsSpace: rgb, colors: [color(1, 0.85, 0.55, 0.55), color(1, 0.7, 0.4, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(sun, startCenter: CGPoint(x: 512, y: 430), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 430), endRadius: 360, options: [])

// The notch: a black tab hanging from the top edge.
fill(CGPath(roundedRect: CGRect(x: 322, y: 774, width: 380, height: 190), cornerWidth: 48, cornerHeight: 48, transform: nil),
     color(0, 0, 0))

// MARK: Perch

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: color(0, 0, 0, 0.3))
fill(CGPath(roundedRect: CGRect(x: 236, y: 300, width: 552, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil),
     color(0.36, 0.20, 0.30))
ctx.restoreGState()
fill(CGPath(roundedRect: CGRect(x: 250, y: 320, width: 524, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil),
     color(1, 1, 1, 0.16))

// MARK: Bird

let cream = color(1.00, 0.97, 0.90)
let creamShade = color(0.96, 0.86, 0.74)
let tan = color(0.90, 0.72, 0.56)
let tanDark = color(0.80, 0.60, 0.46)
let orange = color(1.00, 0.66, 0.20)
let orangeDark = color(0.93, 0.50, 0.14)
let ink = color(0.12, 0.09, 0.26)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: color(0.15, 0.05, 0.2, 0.35))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)

// Tail feathers, fanned out behind the body.
fill(ellipse(cx: 318, cy: 452, w: 230, h: 62, tilt: 24), tanDark)
fill(ellipse(cx: 326, cy: 420, w: 220, h: 60, tilt: 8), tan)

// Legs and feet, gripping the perch.
for x in [476.0, 548.0] as [CGFloat] {
    fill(CGPath(roundedRect: CGRect(x: x, y: 322, width: 14, height: 44), cornerWidth: 7, cornerHeight: 7, transform: nil), orangeDark)
    fill(ellipse(cx: x + 7, cy: 330, w: 46, h: 20), orange)
}

// Body and head as one plump shape, shaded towards the belly.
let silhouette = CGMutablePath()
silhouette.addPath(ellipse(cx: 518, cy: 468, w: 344, h: 262, tilt: 6))
silhouette.addPath(ellipse(cx: 640, cy: 598, w: 196, h: 190))
gradientFill(silhouette, top: cream, bottom: creamShade, from: 690, to: 340)

// Lighter chest.
fill(ellipse(cx: 590, cy: 440, w: 170, h: 150, tilt: -10), color(1, 1, 1, 0.45))

// Wing: a folded leaf shape with two feather layers.
let wing = CGMutablePath()
wing.move(to: CGPoint(x: 398, y: 530))
wing.addCurve(to: CGPoint(x: 600, y: 420), control1: CGPoint(x: 470, y: 590), control2: CGPoint(x: 590, y: 530))
wing.addCurve(to: CGPoint(x: 398, y: 530), control1: CGPoint(x: 500, y: 372), control2: CGPoint(x: 392, y: 420))
fill(wing, tan)
let feather = CGMutablePath()
feather.move(to: CGPoint(x: 420, y: 500))
feather.addCurve(to: CGPoint(x: 566, y: 430), control1: CGPoint(x: 480, y: 530), control2: CGPoint(x: 556, y: 496))
feather.addCurve(to: CGPoint(x: 420, y: 500), control1: CGPoint(x: 496, y: 404), control2: CGPoint(x: 424, y: 440))
fill(feather, tanDark)

// Beak, in two tones.
let upper = CGMutablePath()
upper.move(to: CGPoint(x: 722, y: 628)); upper.addLine(to: CGPoint(x: 812, y: 596)); upper.addLine(to: CGPoint(x: 724, y: 592))
upper.closeSubpath()
fill(upper, orange)
let lower = CGMutablePath()
lower.move(to: CGPoint(x: 724, y: 594)); lower.addLine(to: CGPoint(x: 786, y: 592)); lower.addLine(to: CGPoint(x: 722, y: 568))
lower.closeSubpath()
fill(lower, orangeDark)

// Cheek and eye.
fill(ellipse(cx: 648, cy: 562, w: 58, h: 34), color(1.0, 0.55, 0.55, 0.45))
fill(ellipse(cx: 662, cy: 618, w: 38, h: 38), ink)
fill(ellipse(cx: 671, cy: 628, w: 13, h: 13), color(1, 1, 1))

ctx.endTransparencyLayer()
ctx.restoreGState()
ctx.restoreGState()
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
rep.size = NSSize(width: size, height: size)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
