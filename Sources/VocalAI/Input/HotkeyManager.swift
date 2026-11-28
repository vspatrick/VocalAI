import Carbon.HIToolbox
import Foundation

/// Carbon hotkeys: they work from a background app with no extra permission.
@MainActor
final class HotkeyManager {
  static let shared = HotkeyManager()

  private var handlers: [UInt32: () -> Void] = [:]
  private var hotKeyRefs: [EventHotKeyRef] = []
  private var eventHandler: EventHandlerRef?
  private var installed = false

  private let signature: OSType = 0x5641_4921  // 'VAI!'

  func register(keyCode: Int, carbonModifiers: Int, id: UInt32, action: @escaping () -> Void) {
    installHandlerIfNeeded()
    handlers[id] = action

    var hotKeyID = EventHotKeyID(signature: signature, id: id)
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      UInt32(keyCode),
      UInt32(carbonModifiers),
      hotKeyID,
      GetApplicationEventTarget(),
      0,
      &ref
    )
    _ = hotKeyID
    if status == noErr, let ref {
      hotKeyRefs.append(ref)
    } else {
      NSLog("VocalAI: impossible d'enregistrer le raccourci \(id) (erreur \(status))")
    }
  }

  func fire(_ id: UInt32) {
    handlers[id]?()
  }

  private func installHandlerIfNeeded() {
    guard !installed else { return }
    var eventType = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
      guard let event else { return OSStatus(eventNotHandledErr) }
      var hotKeyID = EventHotKeyID()
      let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
      )
      guard status == noErr else { return OSStatus(eventNotHandledErr) }
      let id = hotKeyID.id
      Task { @MainActor in HotkeyManager.shared.fire(id) }
      return noErr
    }
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      callback,
      1,
      &eventType,
      nil,
      &eventHandler
    )
    installed = status == noErr
    if !installed {
      NSLog("VocalAI: installation du gestionnaire de raccourcis impossible (\(status))")
    }
  }
}
