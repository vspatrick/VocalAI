import AppKit
import ApplicationServices
import VocalAICore

/// Watches the frontmost app for new windows, sheets and dialogs, and reports
/// them so the app can announce what just appeared.
@MainActor
final class AXChangeWatcher {
  static weak var current: AXChangeWatcher?

  var onTarget: ((PointerTarget) -> Void)?

  private let resolver = PointerResolver()
  private var observer: AXObserver?
  private var observedPID: pid_t = 0
  private var workspaceToken: NSObjectProtocol?
  private var lastAnnouncement: (key: String, date: Date)?
  private var enabled = true

  init() {
    AXChangeWatcher.current = self
  }

  func start() {
    workspaceToken = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.observeFrontmost() }
    }
    if enabled { observeFrontmost() }
  }

  func stop() {
    if let workspaceToken {
      NSWorkspace.shared.notificationCenter.removeObserver(workspaceToken)
      self.workspaceToken = nil
    }
    teardown()
    if AXChangeWatcher.current === self {
      AXChangeWatcher.current = nil
    }
  }

  func setEnabled(_ value: Bool) {
    enabled = value
    if value {
      observeFrontmost()
    } else {
      teardown()
    }
  }

  fileprivate func handle(element: AXUIElement) {
    guard enabled else { return }
    let target = resolver.resolve(element: element)
    guard target.kind == .window else { return }
    guard target.bestLabel != nil || target.windowTitle != nil else { return }

    let key = "\(target.role)|\(target.bestLabel ?? "")|\(target.windowTitle ?? "")"
    let now = Date()
    if let lastAnnouncement, lastAnnouncement.key == key,
      now.timeIntervalSince(lastAnnouncement.date) < 2
    {
      return
    }
    lastAnnouncement = (key, now)
    onTarget?(target)
  }

  private func observeFrontmost() {
    guard enabled else { return }
    guard let app = NSWorkspace.shared.frontmostApplication else { return }
    guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
    observe(pid: app.processIdentifier)
  }

  private func observe(pid: pid_t) {
    guard pid > 0, pid != observedPID else { return }
    teardown()

    var observerRef: AXObserver?
    guard AXObserverCreate(pid, axChangeCallback, &observerRef) == .success,
      let observerRef
    else { return }

    let appElement = AXUIElementCreateApplication(pid)
    for notification in ["AXWindowCreated", "AXSheetCreated", "AXDialogCreated"] {
      AXObserverAddNotification(observerRef, appElement, notification as CFString, nil)
    }
    CFRunLoopAddSource(
      CFRunLoopGetCurrent(),
      AXObserverGetRunLoopSource(observerRef),
      .commonModes
    )
    observer = observerRef
    observedPID = pid
  }

  private func teardown() {
    if let observer {
      CFRunLoopRemoveSource(
        CFRunLoopGetCurrent(),
        AXObserverGetRunLoopSource(observer),
        .commonModes
      )
    }
    observer = nil
    observedPID = 0
  }
}

private func axChangeCallback(
  _ observer: AXObserver,
  _ element: AXUIElement,
  _ notification: CFString,
  _ refcon: UnsafeMutableRawPointer?
) {
  Task { @MainActor in
    AXChangeWatcher.current?.handle(element: element)
  }
}
