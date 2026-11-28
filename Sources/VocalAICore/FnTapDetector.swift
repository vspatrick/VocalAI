import Foundation

/// Recognises a clean tap of the fn key: pressed alone, briefly, then released.
/// Companion keys (fn+arrow = Home, fn+delete, function keys) invalidate the tap
/// so ordinary keyboard use never triggers the announcement.
public struct FnTapDetector: Sendable {
  public var minimumDuration: TimeInterval
  public var maximumDuration: TimeInterval

  private var downAt: Date?
  private var usedWithKey = false

  public init(minimumDuration: TimeInterval = 0.02, maximumDuration: TimeInterval = 0.6) {
    self.minimumDuration = minimumDuration
    self.maximumDuration = maximumDuration
  }

  /// Feed the current state on every poll. Returns true on the poll where a
  /// clean tap was released.
  public mutating func update(fnDown: Bool, at now: Date, companionKeyDown: Bool) -> Bool {
    if fnDown {
      if downAt == nil {
        downAt = now
        usedWithKey = false
      }
      if companionKeyDown {
        usedWithKey = true
      }
      return false
    }

    guard let start = downAt else { return false }
    downAt = nil
    let duration = now.timeIntervalSince(start)
    let isTap = !usedWithKey && duration >= minimumDuration && duration <= maximumDuration
    usedWithKey = false
    return isTap
  }

  public var isPressed: Bool { downAt != nil }
}
