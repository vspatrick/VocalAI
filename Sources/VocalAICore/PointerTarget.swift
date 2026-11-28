import CoreGraphics
import Foundation

/// What kind of thing sits under the pointer. Drives the whole pipeline:
/// text and controls are answered instantly from the accessibility tree,
/// images and unknown areas need pixels and a model.
public enum TargetKind: String, Sendable, CaseIterable {
  case text
  case control
  case image
  case window
  case unknown
}

/// A rectangle in the accessibility coordinate space: origin at the top-left
/// of the primary display, y growing downwards.
public struct PointerRect: Sendable, Equatable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public init(_ rect: CGRect) {
    self.init(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
  }

  public var cgRect: CGRect {
    CGRect(x: x, y: y, width: width, height: height)
  }

  public var isEmpty: Bool {
    width <= 0.5 || height <= 0.5
  }

  public var area: Double {
    max(0, width) * max(0, height)
  }
}

public struct PointerChild: Sendable, Equatable {
  public var role: String
  public var title: String?
  public var descriptionText: String?

  public init(role: String, title: String? = nil, descriptionText: String? = nil) {
    self.role = role
    self.title = title
    self.descriptionText = descriptionText
  }
}

/// A snapshot of the accessibility element under the pointer.
public struct PointerTarget: Sendable, Equatable {
  public var role: String
  public var subrole: String?
  public var title: String?
  public var descriptionText: String?
  public var help: String?
  public var value: String?
  public var selectedText: String?
  public var isEnabled: Bool
  public var isFocused: Bool
  public var isRequired: Bool
  public var isInvalid: Bool
  public var placeholder: String?
  public var actions: [String]
  public var frame: PointerRect?
  public var appName: String?
  public var windowTitle: String?
  public var children: [PointerChild]
  public var kind: TargetKind

  public init(
    role: String,
    subrole: String? = nil,
    title: String? = nil,
    descriptionText: String? = nil,
    help: String? = nil,
    value: String? = nil,
    selectedText: String? = nil,
    isEnabled: Bool = true,
    isFocused: Bool = false,
    isRequired: Bool = false,
    isInvalid: Bool = false,
    placeholder: String? = nil,
    actions: [String] = [],
    frame: PointerRect? = nil,
    appName: String? = nil,
    windowTitle: String? = nil,
    children: [PointerChild] = [],
    kind: TargetKind = .unknown
  ) {
    self.role = role
    self.subrole = subrole
    self.title = title
    self.descriptionText = descriptionText
    self.help = help
    self.value = value
    self.selectedText = selectedText
    self.isEnabled = isEnabled
    self.isFocused = isFocused
    self.isRequired = isRequired
    self.isInvalid = isInvalid
    self.placeholder = placeholder
    self.actions = actions
    self.frame = frame
    self.appName = appName
    self.windowTitle = windowTitle
    self.children = children
    self.kind = kind
  }

  /// Shortest reliable human name for the element.
  public var bestLabel: String? {
    let candidates = [title, descriptionText, help, selectedText, value]
    for candidate in candidates {
      guard let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
      else {
        continue
      }
      // Long values are content, not names.
      if text.count <= 120 {
        return text
      }
    }
    return nil
  }

  /// Text this element carries, if any.
  public var textContent: String? {
    let candidates = [selectedText, value, title]
    for candidate in candidates {
      guard let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
      else {
        continue
      }
      if text.count > 1 {
        return text
      }
    }
    return nil
  }

  public var isPressable: Bool {
    actions.contains { $0.hasPrefix("AXPress") } || actions.contains("AXPick")
  }
}

extension String {
  var trimmedOrNil: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
