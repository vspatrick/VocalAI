import CoreGraphics
import Foundation

/// The modifier combination held down to start listening.
/// Deliberately limited to combinations that are not used for typing, because
/// the app watches modifier flags rather than a key combination.
public enum ActivationModifiers: String, CaseIterable, Sendable {
  case controlOption = "control+option"
  case controlShift = "control+shift"
  case optionShift = "option+shift"
  case option = "option"
  case control = "control"

  public var label: String {
    switch self {
    case .controlOption: return "⌃⌥"
    case .controlShift: return "⌃⇧"
    case .optionShift: return "⌥⇧"
    case .option: return "⌥"
    case .control: return "⌃"
    }
  }

  public var eventFlags: CGEventFlags {
    switch self {
    case .controlOption: return [.maskControl, .maskAlternate]
    case .controlShift: return [.maskControl, .maskShift]
    case .optionShift: return [.maskAlternate, .maskShift]
    case .option: return [.maskAlternate]
    case .control: return [.maskControl]
    }
  }

  /// A single modifier is triggered by ordinary typing, so the menu warns.
  public var isSingleModifier: Bool {
    self == .option || self == .control
  }

  public var menuTitle: String {
    isSingleModifier ? "\(label) seul (déconseillé)" : label
  }

  public static var allEventFlags: CGEventFlags {
    [.maskControl, .maskAlternate, .maskShift, .maskCommand]
  }
}
