#!/usr/bin/env swift
import AppKit

// 600×400 pt window, rendered at 2x then tagged 144 dpi.
let canvas = NSSize(width: 1200, height: 800)
let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 800,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
rep.size = canvas

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.shouldAntialias = true

NSColor(srgbRed: 0.055, green: 0.063, blue: 0.078, alpha: 1).setFill()
NSRect(origin: .zero, size: canvas).fill()

// Soft light behind the app slot (Finder places the icon at 140,190 pt).
if let glow = NSGradient(
  starting: NSColor(srgbRed: 0.16, green: 0.24, blue: 0.62, alpha: 0.55),
  ending: NSColor(srgbRed: 0.055, green: 0.063, blue: 0.078, alpha: 0)
) {
  glow.draw(
    in: NSBezierPath(ovalIn: NSRect(x: 20, y: 160, width: 520, height: 520)),
    relativeCenterPosition: .zero)
}

// Arrow between the two slots.
let arrowColor = NSColor(srgbRed: 0.40, green: 0.50, blue: 0.68, alpha: 0.95)
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 500, y: 400))
arrow.line(to: NSPoint(x: 705, y: 400))
arrow.lineWidth = 7
arrow.lineCapStyle = .round
arrowColor.setStroke()
arrow.stroke()

let head = NSBezierPath()
head.move(to: NSPoint(x: 742, y: 400))
head.line(to: NSPoint(x: 700, y: 426))
head.line(to: NSPoint(x: 700, y: 374))
head.close()
arrowColor.setFill()
head.fill()

// Faint reticle watermark, bottom right.
let ink = NSColor(white: 1, alpha: 0.05)
ink.setStroke()
let markCenter = CGPoint(x: 1070, y: 110)
for angle in [45.0, 135.0, 225.0, 315.0] {
  let path = NSBezierPath()
  path.appendArc(withCenter: markCenter, radius: 58, startAngle: angle - 30, endAngle: angle + 30)
  path.lineWidth = 14
  path.lineCapStyle = .round
  path.stroke()
}

// Instructions.
func centered(_ text: String, y: CGFloat, fontSize: CGFloat, weight: NSFont.Weight, alpha: CGFloat)
{
  let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
    .foregroundColor: NSColor(white: 1, alpha: alpha),
    .kern: 0.2,
  ]
  let string = text as NSString
  let bounds = string.size(withAttributes: attributes)
  string.draw(
    at: NSPoint(x: (canvas.width - bounds.width) / 2, y: y),
    withAttributes: attributes
  )
}

centered("Glissez VocalAI dans Applications", y: 126, fontSize: 30, weight: .medium, alpha: 0.94)
centered(
  "Maintenez ⌃⌥ et pointez pour entendre ce qui est sous le curseur", y: 84, fontSize: 21,
  weight: .regular, alpha: 0.42)

NSGraphicsContext.restoreGraphicsState()

let out = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  .appendingPathComponent("Packaging/dmg-background.png")
if let data = rep.representation(using: .png, properties: [:]) {
  try? data.write(to: out)
}
print("écrit \(out.path)")
