// Draws Perch's app icon (a little bird perched under a notch) and writes a 1024px PNG.
// Usage: swift Tools/make-icon.swift docs/icon.png
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS-style rounded square with a dusk gradient.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(squircle); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
let colors = [NSColor(red: 0.13, green: 0.10, blue: 0.30, alpha: 1).cgColor,
              NSColor(red: 0.55, green: 0.22, blue: 0.45, alpha: 1).cgColor,
              NSColor(red: 1.00, green: 0.55, blue: 0.25, alpha: 1).cgColor] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// The notch: a black tab hanging from the top edge.
let notch = CGRect(x: 512 - 190, y: 924 - 150, width: 380, height: 190)
ctx.addPath(CGPath(roundedRect: notch, cornerWidth: 48, cornerHeight: 48, transform: nil))
ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()

// The perch: a soft bar the bird sits on.
ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
ctx.addPath(CGPath(roundedRect: CGRect(x: 250, y: 318, width: 524, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
ctx.fillPath()

// The bird: plain rounded shapes in cream.
let cream = NSColor(red: 1.0, green: 0.96, blue: 0.88, alpha: 1).cgColor
ctx.setFillColor(cream)
ctx.fillEllipse(in: CGRect(x: 380, y: 340, width: 290, height: 230))          // body
ctx.fillEllipse(in: CGRect(x: 530, y: 480, width: 170, height: 170))          // head
ctx.move(to: CGPoint(x: 395, y: 470)); ctx.addLine(to: CGPoint(x: 280, y: 540)) // tail
ctx.addLine(to: CGPoint(x: 420, y: 400)); ctx.closePath(); ctx.fillPath()
ctx.setFillColor(NSColor(red: 1.0, green: 0.72, blue: 0.2, alpha: 1).cgColor)    // beak
ctx.move(to: CGPoint(x: 690, y: 590)); ctx.addLine(to: CGPoint(x: 770, y: 560))
ctx.addLine(to: CGPoint(x: 690, y: 535)); ctx.closePath(); ctx.fillPath()
ctx.setFillColor(NSColor(red: 0.13, green: 0.10, blue: 0.30, alpha: 1).cgColor)  // eye and wing
ctx.fillEllipse(in: CGRect(x: 628, y: 575, width: 30, height: 30))
ctx.setFillColor(NSColor(red: 0.95, green: 0.82, blue: 0.70, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: 420, y: 400, width: 170, height: 110))
ctx.restoreGState()
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
rep.size = NSSize(width: size, height: size)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
