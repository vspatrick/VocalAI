import AppKit

/// Menu-bar version of the app icon: four reticle brackets around a dot.
/// Drawn as a template image so macOS inverts it for light and dark menu bars.
enum StatusGlyph {
  static func reticle(pointSize: CGFloat = 18) -> NSImage {
    let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
      let scale = pointSize / 18.0
      let center = CGPoint(x: rect.midX, y: rect.midY)
      let radius = 6.6 * scale
      let lineWidth = 1.5 * scale
      let sweep: CGFloat = 60

      NSColor.black.setStroke()
      for angle in [45.0, 135.0, 225.0, 315.0] {
        let path = NSBezierPath()
        path.appendArc(
          withCenter: center,
          radius: radius,
          startAngle: angle - sweep / 2,
          endAngle: angle + sweep / 2
        )
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.stroke()
      }

      let dotRadius = 1.55 * scale
      NSColor.black.setFill()
      NSBezierPath(
        ovalIn: NSRect(
          x: center.x - dotRadius, y: center.y - dotRadius,
          width: dotRadius * 2, height: dotRadius * 2
        )
      ).fill()
      return true
    }
    image.isTemplate = true
    return image
  }

  /// Same glyph with the centre dot enlarged, used while listening.
  static func listening(pointSize: CGFloat = 18) -> NSImage {
    let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
      let scale = pointSize / 18.0
      let center = CGPoint(x: rect.midX, y: rect.midY)
      let radius = 6.6 * scale
      let lineWidth = 1.5 * scale
      let sweep: CGFloat = 66

      NSColor.black.setStroke()
      for angle in [45.0, 135.0, 225.0, 315.0] {
        let path = NSBezierPath()
        path.appendArc(
          withCenter: center,
          radius: radius,
          startAngle: angle - sweep / 2,
          endAngle: angle + sweep / 2
        )
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.stroke()
      }

      let dotRadius = 2.75 * scale
      NSColor.black.setFill()
      NSBezierPath(
        ovalIn: NSRect(
          x: center.x - dotRadius, y: center.y - dotRadius,
          width: dotRadius * 2, height: dotRadius * 2
        )
      ).fill()
      return true
    }
    image.isTemplate = true
    return image
  }
}
