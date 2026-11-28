import CoreGraphics
import Foundation
import VocalAICore

/// Watches the Control and Option keys without asking for any permission:
/// it samples the session modifier flags instead of installing an event tap.
@MainActor
final class ModifierWatcher {
  var onBecomeActive: (() -> Void)?
  var onBecomeInactive: (() -> Void)?
  var onTick: ((_ escapePressed: Bool) -> Void)?

  private var timer: Timer?
  private var isDown = false
  private var downSamples = 0
  private var upSamples = 0
  private let requiredSamples = 2
  private var requiredFlags: CGEventFlags = [.maskControl, .maskAlternate]

  private let escapeKeyCode = CGKeyCode(53)

  /// Changes the combination without restarting the watcher.
  func setModifiers(_ flags: CGEventFlags) {
    guard flags != requiredFlags else { return }
    requiredFlags = flags
    if isDown {
      isDown = false
      onBecomeInactive?()
    }
    downSamples = 0
    upSamples = 0
  }

  var currentModifiers: CGEventFlags { requiredFlags }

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

  private func poll() {
    let flags = CGEventSource.flagsState(.combinedSessionState)
    let pressed = flags.intersection(ActivationModifiers.allEventFlags)
    let down = pressed == requiredFlags

    if down {
      downSamples += 1
      upSamples = 0
    } else {
      upSamples += 1
      downSamples = 0
    }

    if !isDown && downSamples >= requiredSamples {
      isDown = true
      onBecomeActive?()
    } else if isDown && upSamples >= requiredSamples {
      isDown = false
      onBecomeInactive?()
      return
    }

    guard isDown else { return }
    let escape = CGEventSource.keyState(.combinedSessionState, key: escapeKeyCode)
    onTick?(escape)
  }

  var isWatching: Bool {
    timer != nil
  }
}
