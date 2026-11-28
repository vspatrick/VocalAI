import AppKit
import CoreGraphics
import VocalAICore

/// Watches a single key that means "Où suis-je ?".
///
/// `CGEventSource.flagsState` does not report fn when pressed alone, so this
/// uses a listen-only tap on `flagsChanged`, which carries the raw modifier
/// state and the key code. Two keys are supported:
/// - `fn` / 🌐 : detected through `maskSecondaryFn`.
/// - right Option : key code 61, reliable on every Apple keyboard.
@MainActor
final class AnnounceKeyWatcher {
  static weak var current: AnnounceKeyWatcher?

  var onTap: (() -> Void)?
  var onFlagsChanged: ((CGEventFlags, Int64) -> Void)?

  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var pollTimer: Timer?
  private var detector = FnTapDetector()
  private var suspended = false
  private var rightOptionDown = false
  private var keyPressedDuringHold = false
  private(set) var isUsingEventTap = false
  private(set) var lastFlags: CGEventFlags = []
  private var mode: AnnouncementKey = .rightOption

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

  private let rightOptionKeyCode: Int64 = 61

  init() {
    AnnounceKeyWatcher.current = self
  }

  func setMode(_ mode: AnnouncementKey) {
    self.mode = mode
    detector = FnTapDetector()
  }

  func start() {
    guard tap == nil, pollTimer == nil else { return }
    if !startTap() {
      startPolling()
    }
  }

  func stop() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: false)
    }
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
    }
    tap = nil
    source = nil
    pollTimer?.invalidate()
    pollTimer = nil
    isUsingEventTap = false
    if AnnounceKeyWatcher.current === self {
      AnnounceKeyWatcher.current = nil
    }
  }

  func setSuspended(_ value: Bool) {
    suspended = value
    if value {
      detector = FnTapDetector()
    }
  }

  fileprivate func reenableTap() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: true)
    }
  }

  fileprivate func note(flags: CGEventFlags, keyCode: Int64) {
    lastFlags = flags
    onFlagsChanged?(flags, keyCode)
    guard !suspended else { return }

    if keyCode == rightOptionKeyCode {
      rightOptionDown = flags.contains(.maskAlternate)
    }

    switch mode {
    case .function:
      evaluate(down: flags.contains(.maskSecondaryFn), flags: flags, ignoreAlternate: false)
    case .rightOption:
      evaluate(down: rightOptionDown, flags: flags, ignoreAlternate: true)
    }
  }

  fileprivate func noteKeyDown() {
    if detector.isPressed {
      keyPressedDuringHold = true
    }
  }

  private func evaluate(down: Bool, flags: CGEventFlags, ignoreAlternate: Bool) {
    var modifiers = otherModifiers
    if ignoreAlternate {
      modifiers.remove(.maskAlternate)
    }
    let otherModifierDown = !flags.intersection(modifiers).isEmpty
    let companionDown =
      otherModifierDown || keyPressedDuringHold
      || companionKeys.contains { CGEventSource.keyState(.combinedSessionState, key: $0) }

    let fired = detector.update(fnDown: down, at: Date(), companionKeyDown: companionDown)
    if !down {
      keyPressedDuringHold = false
    }
    if fired {
      onTap?()
    }
  }

  // MARK: - Sources

  private func startTap() -> Bool {
    let mask =
      CGEventMask(1 << CGEventType.flagsChanged.rawValue)
      | CGEventMask(1 << CGEventType.keyDown.rawValue)
    guard
      let created = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: mask,
        callback: announceKeyCallback,
        userInfo: nil
      )
    else { return false }

    guard let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0) else {
      return false
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
    CGEvent.tapEnable(tap: created, enable: true)
    tap = created
    source = runLoopSource
    isUsingEventTap = true
    return true
  }

  private func startPolling() {
    let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, !self.suspended else { return }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        self.lastFlags = flags
        // Polling cannot tell left from right Option; fn remains usable.
        self.evaluate(down: flags.contains(.maskSecondaryFn), flags: flags, ignoreAlternate: false)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    pollTimer = timer
  }
}

private func announceKeyCallback(
  _ proxy: CGEventTapProxy,
  _ type: CGEventType,
  _ event: CGEvent,
  _ refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    Task { @MainActor in
      AnnounceKeyWatcher.current?.reenableTap()
    }
    return Unmanaged.passUnretained(event)
  }

  if type == .keyDown {
    // Only a keystroke made while a candidate modifier is held matters, which
    // keeps the tap quiet during ordinary typing.
    guard event.flags.contains(.maskAlternate) || event.flags.contains(.maskSecondaryFn) else {
      return Unmanaged.passUnretained(event)
    }
    Task { @MainActor in
      AnnounceKeyWatcher.current?.noteKeyDown()
    }
    return Unmanaged.passUnretained(event)
  }

  let flags = event.flags
  let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
  Task { @MainActor in
    AnnounceKeyWatcher.current?.note(flags: flags, keyCode: keyCode)
  }
  return Unmanaged.passUnretained(event)
}
