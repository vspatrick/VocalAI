import AppKit
import ApplicationServices
import VocalAICore

/// Reads the accessibility element under the pointer and walks up to the
/// window so every target knows which app and window it belongs to.
@MainActor
final class PointerResolver {
  private let systemWide = AXUIElementCreateSystemWide()
  private let maxAncestors = 10
  private let maxChildren = 14

  init() {
    AXUIElementSetMessagingTimeout(systemWide, 0.5)
  }

  func resolve(at point: CGPoint) -> PointerTarget? {
    guard AXIsProcessTrusted() else { return nil }
    var element: AXUIElement?
    let error = AXUIElementCopyElementAtPosition(
      systemWide, Float(point.x), Float(point.y), &element)
    guard error == .success, let element else { return nil }
    return snapshot(element)
  }

  /// Snapshot for an element obtained elsewhere (window notifications).
  func resolve(element: AXUIElement) -> PointerTarget {
    snapshot(element)
  }

  /// The element that currently has keyboard focus.
  func focusedTarget() -> PointerTarget? {
    guard AXIsProcessTrusted() else { return nil }
    var raw: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        systemWide,
        kAXFocusedUIElementAttribute as CFString,
        &raw
      ) == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID()
    else {
      return nil
    }
    return snapshot(raw as! AXUIElement)
  }

  func resolveWindow(at point: CGPoint) -> PointerTarget? {
    guard AXIsProcessTrusted() else { return nil }
    var element: AXUIElement?
    let error = AXUIElementCopyElementAtPosition(
      systemWide, Float(point.x), Float(point.y), &element)
    guard error == .success, let element else { return nil }

    var windowElement = element
    for _ in 0..<maxAncestors {
      let role = string(windowElement, kAXRoleAttribute) ?? ""
      if TargetClassifier.normalize(role) == "Window" { break }
      guard let parent: AXUIElement = attribute(windowElement, kAXParentAttribute) else { break }
      windowElement = parent
    }
    return snapshot(windowElement)
  }

  // MARK: - Snapshot

  private func snapshot(_ element: AXUIElement) -> PointerTarget {
    let role = string(element, kAXRoleAttribute) ?? "AXUnknown"
    let subrole = string(element, kAXSubroleAttribute)
    let title = string(element, kAXTitleAttribute)
    let description = string(element, kAXDescriptionAttribute)
    let help = string(element, kAXHelpAttribute)
    let value = stringValue(element, kAXValueAttribute) ?? string(element, kAXURLAttribute)
    let selectedText = string(element, kAXSelectedTextAttribute)
    let enabled = bool(element, kAXEnabledAttribute) ?? true
    let focused = bool(element, kAXFocusedAttribute) ?? false
    let required = bool(element, "AXRequired") ?? false
    let invalidRaw = string(element, "AXInvalid")?.lowercased()
    let invalid = invalidRaw == "true" || invalidRaw == "1" || invalidRaw == "attribute"
    let placeholder = string(element, "AXPlaceholderValue")
    let actions = actionNames(element)
    let frame: PointerRect? = rect(element)
    let children = childSnapshots(element)

    var appName: String?
    var windowTitle: String?
    var cursor = element
    for _ in 0..<maxAncestors {
      let ancestorRole = TargetClassifier.normalize(string(cursor, kAXRoleAttribute) ?? "")
      if ancestorRole == "Window", windowTitle == nil {
        windowTitle = string(cursor, kAXTitleAttribute)
      }
      if ancestorRole == "Application" || ancestorRole.isEmpty {
        break
      }
      guard let parent: AXUIElement = attribute(cursor, kAXParentAttribute) else { break }
      cursor = parent
    }
    appName = owningApplicationName(element)

    var pid: pid_t = 0
    AXUIElementGetPid(element, &pid)
    if appName == nil, pid > 0 {
      appName = NSRunningApplication(processIdentifier: pid)?.localizedName
    }

    let hasText = [title, description, value, selectedText]
      .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .contains { !$0.isEmpty }
    let kind = TargetClassifier.kind(
      role: role,
      subrole: subrole,
      hasText: hasText,
      actions: actions,
      childCount: children.count
    )

    return PointerTarget(
      role: role,
      subrole: subrole,
      title: title,
      descriptionText: description,
      help: help,
      value: value,
      selectedText: selectedText,
      isEnabled: enabled,
      isFocused: focused,
      isRequired: required,
      isInvalid: invalid,
      placeholder: placeholder,
      actions: actions,
      frame: frame,
      appName: appName,
      windowTitle: windowTitle,
      children: children,
      kind: kind
    )
  }

  private func childSnapshots(_ element: AXUIElement) -> [PointerChild] {
    guard let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) else { return [] }
    return children.prefix(maxChildren).map { child in
      PointerChild(
        role: string(child, kAXRoleAttribute) ?? "",
        title: string(child, kAXTitleAttribute) ?? stringValue(child, kAXValueAttribute),
        descriptionText: string(child, kAXDescriptionAttribute)
      )
    }
  }

  private func owningApplicationName(_ element: AXUIElement) -> String? {
    var pid: pid_t = 0
    AXUIElementGetPid(element, &pid)
    guard pid > 0 else { return nil }
    return NSRunningApplication(processIdentifier: pid)?.localizedName
  }

  // MARK: - Attribute helpers

  private func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var raw: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, key as CFString, &raw)
    guard status == .success, let raw else { return nil }
    return raw as? T
  }

  private func string(_ element: AXUIElement, _ key: String) -> String? {
    if let value: String = attribute(element, key) {
      let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }
    if let number: NSNumber = attribute(element, key) {
      return number.stringValue
    }
    return nil
  }

  private func stringValue(_ element: AXUIElement, _ key: String) -> String? {
    var raw: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, key as CFString, &raw)
    guard status == .success, let raw else { return nil }
    if let string = raw as? String {
      let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }
    if let number = raw as? NSNumber {
      return number.stringValue
    }
    return nil
  }

  private func bool(_ element: AXUIElement, _ key: String) -> Bool? {
    var raw: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, key as CFString, &raw)
    guard status == .success, let raw else { return nil }
    if let number = raw as? NSNumber { return number.boolValue }
    if let bool = raw as? Bool { return bool }
    return nil
  }

  private func rect(_ element: AXUIElement) -> PointerRect? {
    var positionRaw: CFTypeRef?
    var sizeRaw: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRaw)
        == .success,
      AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRaw) == .success,
      let positionRaw, let sizeRaw,
      CFGetTypeID(positionRaw) == AXValueGetTypeID(),
      CFGetTypeID(sizeRaw) == AXValueGetTypeID()
    else { return nil }

    var point = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(positionRaw as! AXValue, .cgPoint, &point)
    AXValueGetValue(sizeRaw as! AXValue, .cgSize, &size)
    let rect = PointerRect(x: point.x, y: point.y, width: size.width, height: size.height)
    return rect.isEmpty ? nil : rect
  }

  private func actionNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(element, &names) == .success,
      let names = names as? [String]
    else { return [] }
    return names
  }
}
