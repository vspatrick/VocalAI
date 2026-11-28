#!/usr/bin/env swift
import AppKit

let size: CGFloat = 1024
let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  .appendingPathComponent("Packaging/icons", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

// MARK: - Helpers

func newRep(_ px: Int) -> NSBitmapImageRep {
  NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
  )!
}

func render(_ px: Int, _ draw: (CGFloat) -> Void) -> NSBitmapImageRep {
  let rep = newRep(px)
  rep.size = NSSize(width: px, height: px)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSGraphicsContext.current?.imageInterpolation = .high
  NSGraphicsContext.current?.shouldAntialias = true
  let scale = CGFloat(px) / size
  NSGraphicsContext.current!.cgContext.concatenate(CGAffineTransform(scaleX: scale, y: scale))
  draw(size)
  NSGraphicsContext.restoreGraphicsState()
  return rep
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
  let url = outDir.appendingPathComponent(name)
  if let data = rep.representation(using: .png, properties: [:]) {
    try? data.write(to: url)
  }
}

func squircle() -> NSBezierPath {
  NSBezierPath(
    roundedRect: NSRect(x: 84, y: 84, width: 856, height: 856), xRadius: 224, yRadius: 224)
}

func background(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
  guard let gradient = NSGradient(starting: top, ending: bottom) else { return }
  gradient.draw(in: path, angle: -90)
}

func stroke(_ path: NSBezierPath, _ color: NSColor, _ width: CGFloat) {
  color.setStroke()
  path.lineWidth = width
  path.lineCapStyle = .round
  path.lineJoinStyle = .round
  path.stroke()
}

func fill(_ path: NSBezierPath, _ color: NSColor) {
  color.setFill()
  path.fill()
}

func arc(center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat) -> NSBezierPath {
  let path = NSBezierPath()
  path.appendArc(
    withCenter: center, radius: radius, startAngle: from, endAngle: to, clockwise: false)
  return path
}

func roundedBar(center: CGPoint, height: CGFloat, width: CGFloat) -> NSBezierPath {
  let rect = NSRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
  return NSBezierPath(roundedRect: rect, xRadius: width / 2, yRadius: width / 2)
}

let center = CGPoint(x: 512, y: 512)

// MARK: - 1. Viseur qui parle

func drawViseur() {
  background(
    squircle(), NSColor(srgbRed: 0.17, green: 0.18, blue: 0.55, alpha: 1),
    NSColor(srgbRed: 0.08, green: 0.33, blue: 0.78, alpha: 1))

  let focus = CGPoint(x: 486, y: 512)

  let radius: CGFloat = 244
  let sweep: CGFloat = 62
  for angle in [45.0, 135.0, 225.0, 315.0] {
    stroke(
      arc(center: focus, radius: radius, from: angle - sweep / 2, to: angle + sweep / 2),
      NSColor.white.withAlphaComponent(0.97), 50)
  }

  fill(
    NSBezierPath(ovalIn: NSRect(x: focus.x - 38, y: focus.y - 38, width: 76, height: 76)),
    NSColor.white)

  for (index, r) in [318.0, 372.0, 426.0].enumerated() {
    let alpha = 0.95 - CGFloat(index) * 0.16
    stroke(
      arc(center: focus, radius: r, from: -44, to: 44),
      NSColor(srgbRed: 0.62, green: 0.91, blue: 1.0, alpha: alpha), 38)
  }
}

// MARK: - 2. Bulle-curseur

func drawBulle() {
  background(
    squircle(), NSColor(srgbRed: 1.0, green: 0.44, blue: 0.30, alpha: 1),
    NSColor(srgbRed: 0.95, green: 0.65, blue: 0.22, alpha: 1))

  let paper = NSColor(srgbRed: 1.0, green: 0.98, blue: 0.95, alpha: 1)
  let ink = NSColor(srgbRed: 0.90, green: 0.30, blue: 0.20, alpha: 1)

  // One clean silhouette: bubble with a pointer-shaped tail.
  fill(
    NSBezierPath(
      roundedRect: NSRect(x: 214, y: 402, width: 596, height: 392),
      xRadius: 128, yRadius: 128), paper)

  let tail = NSBezierPath()
  tail.move(to: NSPoint(x: 486, y: 430))
  tail.line(to: NSPoint(x: 286, y: 232))
  tail.line(to: NSPoint(x: 596, y: 392))
  tail.close()
  fill(tail, paper)

  let bars: [(CGFloat, CGFloat)] = [(140, 36), (236, 36), (318, 36), (236, 36), (140, 36)]
  let spacing: CGFloat = 82
  let startX = center.x - spacing * CGFloat(bars.count - 1) / 2
  for (index, bar) in bars.enumerated() {
    let x = startX + CGFloat(index) * spacing
    fill(roundedBar(center: CGPoint(x: x, y: 596), height: bar.0, width: bar.1), ink)
  }
}

// MARK: - 3. Anneau et onde

func drawAnneau() {
  background(
    squircle(), NSColor(srgbRed: 0.04, green: 0.45, blue: 0.42, alpha: 1),
    NSColor(srgbRed: 0.09, green: 0.68, blue: 0.55, alpha: 1))

  stroke(
    NSBezierPath(ovalIn: NSRect(x: 244, y: 244, width: 536, height: 536)),
    NSColor.white.withAlphaComponent(0.32), 44)

  let bars: [(CGFloat, CGFloat)] = [(116, 50), (224, 50), (322, 50), (224, 50), (116, 50)]
  let spacing: CGFloat = 104
  let startX = center.x - spacing * CGFloat(bars.count - 1) / 2
  for (index, bar) in bars.enumerated() {
    let x = startX + CGFloat(index) * spacing
    fill(roundedBar(center: CGPoint(x: x, y: center.y), height: bar.0, width: bar.1), .white)
  }
}

// MARK: - Render

let icons: [(String, () -> Void)] = [
  ("01-viseur", drawViseur),
  ("02-bulle-curseur", drawBulle),
  ("03-anneau-onde", drawAnneau),
]

for (name, draw) in icons {
  save(render(1024, { _ in draw() }), "\(name)-1024.png")
  for px in [512, 128, 32] {
    save(render(px, { _ in draw() }), "\(name)-\(px).png")
  }
  print("écrit \(name)")
}
