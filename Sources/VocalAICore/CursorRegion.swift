import CoreGraphics
import Foundation

/// Geometry for "the screen around the cursor", kept free of AppKit so it can
/// be tested with synthetic monitors.
public struct ScreenGeometry: Sendable, Equatable {
  /// Frame in accessibility space: top-left origin, y growing downwards,
  /// origin at the top-left of the primary display.
  public var frame: PointerRect
  /// Backing scale factor (1, 2, ...).
  public var scale: Double

  public init(frame: PointerRect, scale: Double) {
    self.frame = frame
    self.scale = scale
  }
}

public enum CursorRegion {
  /// Converts an AppKit global point (origin bottom-left of the primary
  /// display) into accessibility space (origin top-left).
  public static func accessibilityPoint(fromAppKit point: CGPoint, primaryHeight: Double) -> CGPoint
  {
    CGPoint(x: point.x, y: primaryHeight - point.y)
  }

  /// The inverse conversion, for placing windows.
  public static func appKitPoint(fromAccessibility point: CGPoint, primaryHeight: Double) -> CGPoint
  {
    CGPoint(x: point.x, y: primaryHeight - point.y)
  }

  public static func appKitRect(fromAccessibility rect: CGRect, primaryHeight: Double) -> CGRect {
    CGRect(
      x: rect.minX,
      y: primaryHeight - rect.maxY,
      width: rect.width,
      height: rect.height
    )
  }

  /// Index of the display containing the point, or the nearest one.
  public static func displayIndex(for point: CGPoint, screens: [ScreenGeometry]) -> Int? {
    if let index = screens.firstIndex(where: { $0.frame.cgRect.contains(point) }) {
      return index
    }
    return screens.enumerated().min { lhs, rhs in
      distance(lhs.element.frame.cgRect, point) < distance(rhs.element.frame.cgRect, point)
    }?.offset
  }

  /// Centres a region on the cursor and keeps it inside the display.
  public static func region(around point: CGPoint, size: CGSize, in frame: CGRect) -> CGRect {
    let width = min(size.width, frame.width)
    let height = min(size.height, frame.height)
    var origin = CGPoint(x: point.x - width / 2, y: point.y - height / 2)
    origin.x = min(max(origin.x, frame.minX), frame.maxX - width)
    origin.y = min(max(origin.y, frame.minY), frame.maxY - height)
    return CGRect(origin: origin, size: CGSize(width: width, height: height))
  }

  /// Padding around an element, clamped to the display.
  public static func padded(_ rect: CGRect, by padding: CGFloat, in frame: CGRect) -> CGRect {
    let padded = rect.insetBy(dx: -padding, dy: -padding)
    return padded.intersection(frame).isNull ? rect.intersection(frame) : padded.intersection(frame)
  }

  /// Pixel rect inside a captured display image.
  public static func pixelRect(for rect: CGRect, displayFrame: CGRect, scale: Double) -> CGRect {
    let local = CGRect(
      x: rect.minX - displayFrame.minX,
      y: rect.minY - displayFrame.minY,
      width: rect.width,
      height: rect.height
    )
    return CGRect(
      x: (local.minX * scale).rounded(.down),
      y: (local.minY * scale).rounded(.down),
      width: (local.width * scale).rounded(.up),
      height: (local.height * scale).rounded(.up)
    )
  }

  /// Keeps a rect inside an image's pixel bounds.
  public static func clamp(_ rect: CGRect, to bounds: CGRect) -> CGRect {
    let clamped = rect.intersection(bounds)
    if clamped.isNull || clamped.isEmpty {
      return CGRect(x: 0, y: 0, width: min(bounds.width, 1), height: min(bounds.height, 1))
    }
    return clamped
  }

  private static func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
    let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
    let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
    return dx * dx + dy * dy
  }
}

/// Remembers recently described elements so pointing at the same button twice
/// does not repeat the same sentence.
public struct TargetDeduplicator: Sendable {
  public struct Key: Hashable, Sendable {
    public var role: String
    public var title: String
    public var value: String
    public var frameKey: String

    public init(role: String, title: String, value: String, frameKey: String) {
      self.role = role
      self.title = title
      self.value = value
      self.frameKey = frameKey
    }

    public init(_ target: PointerTarget) {
      let frame =
        target.frame.map { "\(Int($0.x)),\(Int($0.y)),\(Int($0.width)),\(Int($0.height))" } ?? "-"
      self.init(
        role: TargetClassifier.normalize(target.role),
        title: target.bestLabel ?? "",
        value: target.value ?? "",
        frameKey: frame
      )
    }
  }

  private var order: [Key] = []
  private let capacity: Int

  public init(capacity: Int = 24) {
    self.capacity = capacity
  }

  /// Returns true when this key is new and should be spoken.
  public mutating func shouldDescribe(_ key: Key) -> Bool {
    if order.contains(key) { return false }
    order.append(key)
    if order.count > capacity {
      order.removeFirst(order.count - capacity)
    }
    return true
  }

  public mutating func reset() {
    order.removeAll()
  }
}

/// Picks the nearest paragraph in OCR output so reading starts where the user
/// is pointing instead of at the top of the screen.
public struct TextLine: Sendable, Equatable {
  public var text: String
  public var rect: PointerRect

  public init(text: String, rect: PointerRect) {
    self.text = text
    self.rect = rect
  }
}

public enum ParagraphExtractor {
  public static func nearestParagraph(lines: [TextLine], cursor: CGPoint, maxChars: Int) -> String?
  {
    guard !lines.isEmpty else { return nil }

    let anchor = lines.enumerated().min { lhs, rhs in
      lineDistance(lhs.element.rect.cgRect, cursor) < lineDistance(rhs.element.rect.cgRect, cursor)
    }?.offset

    guard let start = anchor else { return nil }

    var collected = [lines[start].text]
    var total = lines[start].text.count
    var lower = start - 1
    var upper = start + 1

    // Do not walk across a paragraph break: stop when the vertical gap to the
    // neighbouring line is clearly larger than one line.
    var topEdge = lines[start].rect.cgRect.minY
    var bottomEdge = lines[start].rect.cgRect.maxY
    let lineHeight = max(lines[start].rect.height, 8)
    let maxGap = max(lineHeight * 1.6, 16)

    // Expand downward, then upward, stopping at paragraph gaps.
    while upper < lines.count && total < maxChars {
      let candidate = lines[upper]
      let gap = candidate.rect.cgRect.minY - bottomEdge
      if gap > maxGap { break }
      if total + candidate.text.count + 1 > maxChars { break }
      collected.append(candidate.text)
      total += candidate.text.count + 1
      bottomEdge = candidate.rect.cgRect.maxY
      upper += 1
    }

    while lower >= 0 && total < maxChars {
      let candidate = lines[lower]
      let gap = topEdge - candidate.rect.cgRect.maxY
      if gap > maxGap { break }
      if total + candidate.text.count + 1 > maxChars { break }
      collected.insert(candidate.text, at: 0)
      total += candidate.text.count + 1
      topEdge = candidate.rect.cgRect.minY
      lower -= 1
    }

    let text = collected.joined(separator: " ").collapsedSpaces
    return text.isEmpty ? nil : text
  }

  private static func lineDistance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
    let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
    let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
    return dx * dx + dy * dy
  }
}
