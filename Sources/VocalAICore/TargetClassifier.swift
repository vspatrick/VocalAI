import Foundation

/// Maps an accessibility role to the pipeline that should answer for it.
public enum TargetClassifier {
  private static let textRoles: Set<String> = [
    "StaticText", "TextField", "TextArea", "SearchField", "Heading", "ComboBox",
    "Text", "WebArea", "Document",
  ]

  private static let controlRoles: Set<String> = [
    "Button", "CheckBox", "RadioButton", "PopUpButton", "MenuButton", "MenuItem",
    "MenuBarItem", "Link", "Tab", "TabGroup", "SegmentedControl", "Slider", "Stepper",
    "Switch", "Toolbar", "DisclosureTriangle", "ColorWell", "Incrementor", "Handle",
    "Menu", "MenuBar", "Toggle",
  ]

  private static let imageRoles: Set<String> = [
    "Image", "Canvas", "Video", "Chart",
  ]

  private static let windowRoles: Set<String> = [
    "Window", "Sheet", "Dialog", "Drawer", "Popover", "SystemWide",
  ]

  /// Strips the `AX` prefix so callers can pass either form.
  public static func normalize(_ role: String) -> String {
    role.hasPrefix("AX") ? String(role.dropFirst(2)) : role
  }

  /// Roles where the user types something: described as fields, not as text.
  /// TextArea is deliberately excluded: it usually holds a document to read.
  public static func isTextInput(_ role: String) -> Bool {
    ["TextField", "SearchField", "SecureTextField", "ComboBox"]
      .contains(normalize(role))
  }

  public static func kind(
    role: String,
    subrole: String?,
    hasText: Bool,
    actions: [String] = [],
    childCount: Int = 0
  ) -> TargetKind {
    let role = normalize(role)
    let subrole = subrole.map(normalize)

    if role == "Group" || role == "GenericElement" || role == "Unknown" {
      // A group with no children and no text is almost always a drawing,
      // a map, a chart canvas or an icon: pixels are needed.
      if childCount == 0 { return .image }
      return hasText ? .text : .unknown
    }
    if windowRoles.contains(role) { return .window }
    if imageRoles.contains(role) { return .image }
    if controlRoles.contains(role) { return .control }
    if textRoles.contains(role) { return .text }
    if subrole == "Heading" { return .text }
    if hasText { return .text }
    if actions.contains(where: { $0.hasPrefix("AXPress") }) { return .control }
    return .unknown
  }
}
