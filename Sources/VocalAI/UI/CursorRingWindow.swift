import AppKit
import VocalAICore

enum RingState {
  case listening
  case thinking
  case speaking

  var color: NSColor {
    switch self {
    case .listening: return .systemBlue
    case .thinking: return .systemOrange
    case .speaking: return .systemGreen
    }
  }
}

/// A click-through ring that shows what is currently being described.
/// It never activates, never takes focus, and follows the pointer across Spaces.
@MainActor
final class CursorRingWindow: NSPanel {
  private let ringView = RingView()
  private var hideWorkItem: DispatchWorkItem?

  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 120, height: 60),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    level = .statusBar
    ignoresMouseEvents = true
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    isMovableByWindowBackground = false
    contentView = ringView
    alphaValue = 0
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  func show(appKitRect: CGRect, label: String, state: RingState, autoHideAfter: TimeInterval? = nil)
  {
    hideWorkItem?.cancel()
    hideWorkItem = nil

    let inset: CGFloat = 6
    let labelHeight: CGFloat = 20
    let frame = appKitRect.insetBy(dx: -inset, dy: -inset)
    let adjusted = NSRect(
      x: frame.minX,
      y: frame.minY - labelHeight,
      width: max(frame.width, 60),
      height: frame.height + labelHeight
    )

    setFrame(adjusted, display: false)
    ringView.elementRect = NSRect(
      x: inset,
      y: 0,
      width: max(appKitRect.width + inset * 2, 40),
      height: max(appKitRect.height + inset * 2, 24)
    ).offsetBy(dx: 0, dy: labelHeight)
    ringView.label = label
    ringView.state = state
    ringView.needsDisplay = true

    if alphaValue < 1 {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.12
        animator().alphaValue = 1
      }
    }
    orderFrontRegardless()

    if let autoHideAfter {
      let item = DispatchWorkItem { [weak self] in self?.hide() }
      hideWorkItem = item
      DispatchQueue.main.asyncAfter(deadline: .now() + autoHideAfter, execute: item)
    }
  }

  func setState(_ state: RingState) {
    ringView.state = state
    ringView.needsDisplay = true
  }

  func hide() {
    hideWorkItem?.cancel()
    hideWorkItem = nil
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.14
      animator().alphaValue = 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard let self, self.alphaValue == 0 else { return }
        self.orderOut(nil)
      }
    }
  }
}

private final class RingView: NSView {
  var elementRect: NSRect = .zero {
    didSet { needsDisplay = true }
  }
  var label: String = "" {
    didSet { needsDisplay = true }
  }
  var state: RingState = .listening {
    didSet { needsDisplay = true }
  }

  override var isFlipped: Bool { false }

  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()

    let ring = elementRect.insetBy(dx: 1.5, dy: 1.5)
    guard ring.width > 2, ring.height > 2 else {
      context.restoreGState()
      return
    }

    let path = NSBezierPath(roundedRect: ring, xRadius: 8, yRadius: 8)
    state.color.withAlphaComponent(0.95).setStroke()
    path.lineWidth = 2.5
    path.stroke()

    state.color.withAlphaComponent(0.08).setFill()
    path.fill()

    if !label.isEmpty {
      drawLabel()
    }

    context.restoreGState()
  }

  private func drawLabel() {
    let font = NSFont.systemFont(ofSize: 11, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor.white,
    ]
    let text = label as NSString
    let textSize = text.size(withAttributes: attributes)
    let padding: CGFloat = 7
    let chipHeight: CGFloat = 18
    let chipWidth = min(textSize.width + padding * 2, max(bounds.width - 4, 40))
    let chipRect = NSRect(
      x: min(max(elementRect.minX + 4, 2), bounds.width - chipWidth - 2),
      y: elementRect.maxY - chipHeight - 2,
      width: chipWidth,
      height: chipHeight
    )

    let chipPath = NSBezierPath(
      roundedRect: chipRect, xRadius: chipHeight / 2, yRadius: chipHeight / 2)
    state.color.withAlphaComponent(0.92).setFill()
    chipPath.fill()

    let textRect = NSRect(
      x: chipRect.minX + padding,
      y: chipRect.minY + (chipHeight - textSize.height) / 2,
      width: chipRect.width - padding * 2,
      height: textSize.height
    )
    text.draw(in: textRect, withAttributes: attributes)
  }
}
