#!/usr/bin/env swift
import AppKit

let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  .appendingPathComponent("Packaging/icons", isDirectory: true)

func newRep(_ w: Int, _ h: Int) -> NSBitmapImageRep {
  NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
  )!
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
  if let data = rep.representation(using: .png, properties: [:]) {
    try? data.write(to: outDir.appendingPathComponent(name))
  }
}

/// Draws the reticle in a `size`×`size` box at 1x points, with a given ink color.
func drawGlyph(in size: CGFloat, ink: NSColor, centre: CGPoint, dotScale: CGFloat = 1.55) {
  let scale = size / 18
  let radius = 6.6 * scale
  let lineWidth = 1.5 * scale
  let sweep: CGFloat = 60

  ink.setStroke()
  for angle in [45.0, 135.0, 225.0, 315.0] {
    let path = NSBezierPath()
    path.appendArc(
      withCenter: centre, radius: radius,
      startAngle: angle - sweep / 2, endAngle: angle + sweep / 2)
    path.lineWidth = lineWidth
    path.lineCapStyle = .round
    path.stroke()
  }

  let dotRadius = dotScale * scale
  ink.setFill()
  NSBezierPath(
    ovalIn: NSRect(
      x: centre.x - dotRadius, y: centre.y - dotRadius,
      width: dotRadius * 2, height: dotRadius * 2)
  ).fill()
}

// Transparent glyph at 1x and 2x, for the menu bar asset if ever needed.
for px in [18, 36, 54] {
  let rep = newRep(px, px)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  drawGlyph(in: CGFloat(px), ink: .black, centre: CGPoint(x: CGFloat(px) / 2, y: CGFloat(px) / 2))
  NSGraphicsContext.restoreGraphicsState()
  save(rep, "menubar-glyph-\(px).png")
}

// Simulation: dark and light menu bars at 2x.
let width = 640
let height = 132
let rep = newRep(width, height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1).setFill()
NSRect(x: 0, y: 66, width: CGFloat(width), height: 66).fill()
drawGlyph(in: 36, ink: .white, centre: CGPoint(x: 44, y: 99))
drawGlyph(
  in: 36, ink: NSColor.white.withAlphaComponent(0.55), centre: CGPoint(x: 104, y: 99), dotScale: 2.6
)

NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: CGFloat(width), height: 66).fill()
drawGlyph(in: 36, ink: .black, centre: CGPoint(x: 44, y: 33))
drawGlyph(
  in: 36, ink: NSColor.black.withAlphaComponent(0.55), centre: CGPoint(x: 104, y: 33), dotScale: 2.6
)

// Small sizes at 1x for legibility.
drawGlyph(in: 18, ink: .white, centre: CGPoint(x: 200, y: 99))
drawGlyph(in: 18, ink: .black, centre: CGPoint(x: 200, y: 33))

NSGraphicsContext.restoreGraphicsState()
save(rep, "menubar-preview.png")
print("écrit menubar-glyph et menubar-preview")
