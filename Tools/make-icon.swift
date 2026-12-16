// Draws Perch's app icon: a little bird perched on a glass bar under a glossy notch, on a dusk tile.
// Same family as Zones, Till and TranslateBar. Writes Resources/AppIcon.iconset and docs/icon.png.
// Usage, from the project root: swift Tools/make-icon.swift && iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit
import CoreImage

/// An ellipse centred on a point and tilted by some degrees.
func ellipse(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat, tilt: CGFloat = 0) -> CGPath {
    var t = CGAffineTransform(translationX: cx, y: cy).rotated(by: tilt * .pi / 180)
    return CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: &t)
}

/// Fills a path with a radial light: bright at `light`, falling off to `shade`.
func lit(_ ctx: CGContext, _ path: CGPath, light: CGPoint, radius: CGFloat, _ colors: [CGColor], _ locations: [CGFloat]) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.drawRadialGradient(gradient(colors, locations), startCenter: light, startRadius: 0, endCenter: light,
                           endRadius: radius, options: [.drawsAfterEndLocation])
    ctx.restoreGState()
}

/// Soft light inside the edge of a shape (rim or bounce light), from one direction.
func innerEdge(_ ctx: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, color: CGColor) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.setShadow(offset: offset, blur: blur, color: color)
    ctx.addRect(CGRect(x: -2000, y: -2000, width: 6000, height: 6000)); ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px), u = s / 1024
    let ctx = canvas(px)
    let inset = 100 * u, side = 824 * u
    let rect = CGRect(x: inset, y: inset, width: side, height: side)
    let body = CGPath(roundedRect: rect, cornerWidth: side * 0.225, cornerHeight: side * 0.225, transform: nil)

    // Dusk: deep indigo above, a warm sunset glow rising from below.
    tile(ctx, px: px, body: body, rect: rect, top: rgb(0.14, 0.10, 0.34), bottom: rgb(0.07, 0.04, 0.15), glows: [
        (CGPoint(x: 512 * u, y: 150 * u), 600 * u, rgb(1.0, 0.52, 0.30, 0.62)),
        (CGPoint(x: 200 * u, y: 760 * u), 520 * u, rgb(0.55, 0.30, 0.95, 0.40)),
    ])

    // MARK: Notch: glossy black glass hanging from the top edge, with a soft glow spilling under it.
    let notchRect = CGRect(x: 322 * u, y: 784 * u, width: 380 * u, height: 200 * u)
    let notch = CGPath(roundedRect: notchRect, cornerWidth: 52 * u, cornerHeight: 52 * u, transform: nil)
    ctx.saveGState()
    ctx.addPath(body); ctx.clip()
    ellipseGlow(ctx, CGPoint(x: 512 * u, y: 760 * u), rx: 300 * u, ry: 90 * u,
                [rgb(1.0, 0.80, 0.60, 0.22), rgb(1.0, 0.80, 0.60, 0)], [0, 1])
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 24 * u, color: rgb(0, 0, 0, 0.55))
    ctx.addPath(notch); ctx.setFillColor(rgb(0.01, 0.01, 0.03)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(notch); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0.10, 0.10, 0.16), rgb(0.01, 0.01, 0.03)]),
                           start: CGPoint(x: 0, y: notchRect.minY), end: CGPoint(x: 0, y: notchRect.minY + 90 * u), options: [])
    ctx.restoreGState()
    // Light catching the notch's lower edge.
    ctx.saveGState()
    ctx.addPath(notch); ctx.setLineWidth(3 * u); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(gradient([white(0.0), white(0.35)]), start: CGPoint(x: 0, y: notchRect.minY + 60 * u),
                           end: CGPoint(x: 0, y: notchRect.minY), options: [])
    ctx.restoreGState()
    // The camera.
    let cam = CGPoint(x: 512 * u, y: 840 * u)
    ctx.addPath(circle(cam, 15 * u)); ctx.setFillColor(rgb(0.05, 0.06, 0.12)); ctx.fillPath()
    ctx.addPath(circle(cam, 8 * u)); ctx.setFillColor(rgb(0.10, 0.16, 0.36)); ctx.fillPath()
    ctx.addPath(circle(CGPoint(x: cam.x - 3 * u, y: cam.y + 3 * u), 3 * u)); ctx.setFillColor(white(0.45)); ctx.fillPath()
    ctx.restoreGState()

    // MARK: Perch: a warm, lit glass branch.
    let barRect = CGRect(x: 236 * u, y: 298 * u, width: 552 * u, height: 36 * u)
    let bar = CGPath(roundedRect: barRect, cornerWidth: 18 * u, cornerHeight: 18 * u, transform: nil)
    dropShadow(ctx, bar, u: u, color: rgb(0.10, 0.02, 0.10, 0.55))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30 * u, color: rgb(1.0, 0.60, 0.30, 0.55))
    ctx.addPath(bar); ctx.setFillColor(rgb(0.80, 0.42, 0.22)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(bar); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(1.0, 0.78, 0.50), rgb(0.88, 0.48, 0.26), rgb(0.62, 0.28, 0.20)], [0, 0.5, 1]),
                           start: CGPoint(x: 0, y: barRect.maxY), end: CGPoint(x: 0, y: barRect.minY), options: [])
    ellipseGlow(ctx, CGPoint(x: barRect.midX - 60 * u, y: barRect.maxY - 9 * u), rx: 220 * u, ry: 7 * u,
                [white(0.75), white(0)], [0, 1])
    ctx.restoreGState()
    rim(ctx, bar, bounds: barRect, u: u, width: 2.5)

    // MARK: Bird, drawn on the 1024 grid.
    ctx.saveGState()
    ctx.scaleBy(x: u, y: u)
    let cream = rgb(1.00, 0.98, 0.93), creamMid = rgb(0.97, 0.89, 0.78), creamShade = rgb(0.80, 0.64, 0.58)
    let tan = rgb(0.90, 0.72, 0.56), tanDark = rgb(0.74, 0.54, 0.42)
    let orange = rgb(1.00, 0.70, 0.26), orangeDark = rgb(0.92, 0.48, 0.14)
    let ink = rgb(0.10, 0.07, 0.22)
    let light = CGPoint(x: 560, y: 700)

    ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: rgb(0.10, 0.02, 0.15, 0.45))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    // Tail feathers, fanned out behind the body.
    let tail1 = ellipse(cx: 318, cy: 452, w: 230, h: 62, tilt: 24)
    let tail2 = ellipse(cx: 326, cy: 420, w: 220, h: 60, tilt: 8)
    lit(ctx, tail1, light: CGPoint(x: 300, y: 520), radius: 200, [tan, tanDark], [0, 1])
    lit(ctx, tail2, light: CGPoint(x: 330, y: 470), radius: 200, [rgb(0.95, 0.80, 0.64), tan], [0, 1])

    // Legs and feet, gripping the perch.
    for x in [476.0, 548.0] as [CGFloat] {
        ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: 322, width: 14, height: 44), cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setFillColor(orangeDark); ctx.fillPath()
        lit(ctx, ellipse(cx: x + 7, cy: 330, w: 46, h: 20), light: CGPoint(x: x, y: 342), radius: 34, [orange, orangeDark], [0, 1])
    }

    // Body and head as one plump shape, lit from above, with warm sunset light bouncing up under the belly.
    // One merged outline, so the head's edge never shows through the body.
    let silhouette = ellipse(cx: 518, cy: 468, w: 344, h: 262, tilt: 6).union(ellipse(cx: 640, cy: 598, w: 196, h: 190))
    lit(ctx, silhouette, light: light, radius: 460, [cream, cream, creamMid, creamShade], [0, 0.3, 0.7, 1])
    innerEdge(ctx, silhouette, offset: CGSize(width: 0, height: 22), blur: 30, color: rgb(1.0, 0.55, 0.35, 0.55))
    innerEdge(ctx, silhouette, offset: CGSize(width: 6, height: -10), blur: 14, color: white(0.55))

    // Lighter chest.
    ellipseGlow(ctx, CGPoint(x: 600, y: 450), rx: 100, ry: 80, [white(0.50), white(0)], [0, 1])

    // Wing: a folded leaf shape with two feather layers, shaded.
    let wing = CGMutablePath()
    wing.move(to: CGPoint(x: 398, y: 530))
    wing.addCurve(to: CGPoint(x: 600, y: 420), control1: CGPoint(x: 470, y: 590), control2: CGPoint(x: 590, y: 530))
    wing.addCurve(to: CGPoint(x: 398, y: 530), control1: CGPoint(x: 500, y: 372), control2: CGPoint(x: 392, y: 420))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: rgb(0.45, 0.25, 0.20, 0.35))
    ctx.addPath(wing); ctx.setFillColor(tan); ctx.fillPath()
    ctx.restoreGState()
    lit(ctx, wing, light: CGPoint(x: 460, y: 560), radius: 230, [rgb(0.96, 0.82, 0.66), tan, tanDark], [0, 0.5, 1])
    let feather = CGMutablePath()
    feather.move(to: CGPoint(x: 420, y: 500))
    feather.addCurve(to: CGPoint(x: 566, y: 430), control1: CGPoint(x: 480, y: 530), control2: CGPoint(x: 556, y: 496))
    feather.addCurve(to: CGPoint(x: 420, y: 500), control1: CGPoint(x: 496, y: 404), control2: CGPoint(x: 424, y: 440))
    lit(ctx, feather, light: CGPoint(x: 470, y: 520), radius: 180, [tan, tanDark, rgb(0.62, 0.43, 0.34)], [0, 0.6, 1])

    // Beak, in two tones.
    let upper = CGMutablePath()
    upper.move(to: CGPoint(x: 722, y: 628)); upper.addLine(to: CGPoint(x: 812, y: 596)); upper.addLine(to: CGPoint(x: 724, y: 592))
    upper.closeSubpath()
    lit(ctx, upper, light: CGPoint(x: 740, y: 630), radius: 90, [rgb(1.0, 0.82, 0.45), orange], [0, 1])
    let lower = CGMutablePath()
    lower.move(to: CGPoint(x: 724, y: 594)); lower.addLine(to: CGPoint(x: 786, y: 592)); lower.addLine(to: CGPoint(x: 722, y: 568))
    lower.closeSubpath()
    ctx.addPath(lower); ctx.setFillColor(orangeDark); ctx.fillPath()

    // Cheek and a glossy eye.
    ellipseGlow(ctx, CGPoint(x: 648, y: 562), rx: 34, ry: 20, [rgb(1.0, 0.50, 0.50, 0.55), rgb(1.0, 0.50, 0.50, 0)], [0, 1])
    lit(ctx, ellipse(cx: 662, cy: 618, w: 40, h: 40), light: CGPoint(x: 668, y: 610), radius: 26, [rgb(0.22, 0.18, 0.42), ink], [0, 1])
    ctx.addPath(ellipse(cx: 671, cy: 629, w: 14, h: 14)); ctx.setFillColor(white(1)); ctx.fillPath()
    ctx.addPath(ellipse(cx: 655, cy: 609, w: 6, h: 6)); ctx.setFillColor(white(0.6)); ctx.fillPath()

    ctx.endTransparencyLayer()
    ctx.restoreGState()

    tileEdge(ctx, body: body, rect: rect, u: u)
    return png(ctx)
}
// MARK: - Shared drawing kit (the same in Till, TranslateBar and Perch, so the icons stay one family)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func white(_ a: CGFloat) -> CGColor { rgb(1, 1, 1, a) }
func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}
func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
}

/// Same pseudo-random numbers at every size, so every icon size has the same grain.
struct Seeded {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) % 1_000_000) / 1_000_000
    }
}

/// A soft elliptical glow: a radial gradient squashed vertically, so it has no hard edge.
func ellipseGlow(_ ctx: CGContext, _ center: CGPoint, rx: CGFloat, ry: CGFloat, _ colors: [CGColor], _ locations: [CGFloat]) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.scaleBy(x: 1, y: ry / rx)
    ctx.drawRadialGradient(gradient(colors, locations), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rx, options: [])
    ctx.restoreGState()
}

/// The tile: a dark base lit by two soft glows, with fine grain so it never bands.
func tile(_ ctx: CGContext, px: Int, body: CGPath, rect: CGRect, top: CGColor, bottom: CGColor,
          glows: [(CGPoint, CGFloat, CGColor)]) {
    let s = CGFloat(px), u = s / 1024
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * u), blur: 30 * u, color: rgb(0, 0, 0, 0.45))
    ctx.addPath(body); ctx.setFillColor(bottom); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(body); ctx.clip()
    ctx.drawLinearGradient(gradient([top, bottom]), start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    for (center, radius, color) in glows {
        ctx.drawRadialGradient(gradient([color, color.copy(alpha: 0)!]), startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }
    if px >= 128 {
        var rnd = Seeded(state: 7)
        var light: [CGRect] = [], dark: [CGRect] = []
        let dot = max(1, s / 1024)
        for _ in 0..<(px * px / 36) {
            let r = CGRect(x: rnd.next() * s, y: rnd.next() * s, width: dot, height: dot)
            if rnd.next() > 0.5 { light.append(r) } else { dark.append(r) }
        }
        ctx.setFillColor(white(0.035)); ctx.fill(light)
        ctx.setFillColor(rgb(0, 0, 0, 0.05)); ctx.fill(dark)
    }
    ctx.restoreGState()
}

/// Thin bevel around the tile, lit along the top.
func tileEdge(_ ctx: CGContext, body: CGPath, rect: CGRect, u: CGFloat) {
    ctx.saveGState()
    ctx.addPath(body); ctx.setLineWidth(3 * u); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(gradient([white(0.45), white(0.06), white(0.12)], [0, 0.5, 1]),
                           start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    ctx.restoreGState()
}

/// Draws what is already on the canvas, blurred, inside `path`: the frosted backdrop of real glass.
func backdropBlur(_ ctx: CGContext, _ path: CGPath, radius: CGFloat) {
    guard let snapshot = ctx.makeImage() else { return }
    let input = CIImage(cgImage: snapshot).clampedToExtent()
    guard let blurred = input.applyingGaussianBlur(sigma: radius).cropped(to: CIImage(cgImage: snapshot).extent) as CIImage?,
          let image = CIContext(options: [.workingColorSpace: space]).createCGImage(blurred, from: blurred.extent) else { return }
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
    ctx.restoreGState()
}

/// The glass surface on top of a shape: lens glow at the edge, a soft highlight on top, a caustic at the bottom.
func glassSurface(_ ctx: CGContext, _ path: CGPath, bounds b: CGRect, u: CGFloat, caustic: CGColor) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    // Edge glow: the shape's own outline, blurred inwards.
    ctx.setShadow(offset: .zero, blur: 26 * u, color: white(0.35))
    ctx.addRect(b.insetBy(dx: -200 * u, dy: -200 * u)); ctx.addPath(path)
    ctx.setFillColor(white(0.10))
    ctx.fillPath(using: .evenOdd)
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ellipseGlow(ctx, CGPoint(x: b.midX, y: b.minY + b.height * 0.04), rx: b.width * 0.36, ry: b.height * 0.14,
                [caustic, caustic.copy(alpha: 0)!], [0, 1])
    ellipseGlow(ctx, CGPoint(x: b.midX - b.width * 0.06, y: b.maxY - b.height * 0.18), rx: b.width * 0.40, ry: b.height * 0.20,
                [white(0.42), white(0.14), white(0)], [0, 0.55, 1])
    ctx.restoreGState()
}

/// Rim light, bright where the light hits (top left) and again at the far edge.
func rim(_ ctx: CGContext, _ path: CGPath, bounds b: CGRect, u: CGFloat, width: CGFloat = 4) {
    ctx.saveGState()
    ctx.addPath(path); ctx.setLineWidth(width * u); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(gradient([white(0.95), white(0.25), white(0.06), white(0.45)], [0, 0.4, 0.65, 1]),
                           start: CGPoint(x: b.minX, y: b.maxY), end: CGPoint(x: b.maxX, y: b.minY), options: [])
    ctx.restoreGState()
}

/// Soft drop shadow of a shape onto what is behind it.
func dropShadow(_ ctx: CGContext, _ path: CGPath, u: CGFloat, color: CGColor) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20 * u), blur: 50 * u, color: color)
    ctx.addPath(path); ctx.setFillColor(white(0.02)); ctx.fillPath()
    ctx.restoreGState()
}

func writeIcons(_ render: (Int) -> Data) {
    let iconset = URL(fileURLWithPath: "Resources/AppIcon.iconset")
    try? FileManager.default.removeItem(at: iconset)
    try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    let sizes: [(Int, String)] = [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
                                  (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
                                  (512, "512x512"), (1024, "512x512@2x")]
    for (px, name) in sizes {
        try! render(px).write(to: iconset.appendingPathComponent("icon_\(name).png"))
    }
    try? FileManager.default.createDirectory(at: URL(fileURLWithPath: "docs"), withIntermediateDirectories: true)
    try! render(1024).write(to: URL(fileURLWithPath: "docs/icon.png"))
    print("wrote \(iconset.path) and docs/icon.png")
}

func canvas(_ px: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

func png(_ ctx: CGContext) -> Data {
    NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

writeIcons(render)
