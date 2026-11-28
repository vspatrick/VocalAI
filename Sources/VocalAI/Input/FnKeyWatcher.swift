import AppKit
import CoreGraphics
import VocalAICore

/// Watches the fn / globe key through the session modifier flags.
/// fn alone is not a hotkey, so it is sampled like the activation modifiers.
@MainActor
final class FnKeyWatcher {
  var onTap: (() -> Void)?

  private var timer: Timer?
  private var detector = FnTapDetector()
  private var suspended = false

  /// Keys that turn fn into Home, End, Page Up/Down, delete, F1–F12…
  private let companionKeys: [CGKeyCode] = [
    123, 124, 125, 126,  // arrows
    115, 119, 116, 121,  // home, end, page up, page down
    51, 117, 114,  // delete, forward delete, insert
    122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,  // F1–F12
  ]

  private let otherModifiers: CGEventFlags = [
    .maskControl, .maskAlternate, .maskShift, .maskCommand,
  ]

  func start() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.poll() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  /// Pauses detection while another gesture owns the keyboard.
  func setSuspended(_ value: Bool) {
    suspended = value
    if value {
      detector = FnTapDetector()
    }
  }

  private func poll() {
    let flags = CGEventSource.flagsState(.combinedSessionState)
    guard !suspended else { return }

    let fnDown = flags.contains(.maskSecondaryFn)
    let otherModifierDown = !flags.intersection(otherModifiers).isEmpty
    let companionDown =
      otherModifierDown
      || companionKeys.contains { CGEventSource.keyState(.combinedSessionState, key: $0) }

    if detector.update(fnDown: fnDown, at: Date(), companionKeyDown: companionDown) {
      onTap?()
    }
  }
}
