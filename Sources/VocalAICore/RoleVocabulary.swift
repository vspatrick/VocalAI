import Foundation

/// French names for the accessibility roles people actually meet.
/// Everything the app says about a control starts here, so it is testable
/// without a screen.
public enum RoleVocabulary {
  private static let table: [String: String] = [
    "Button": "bouton",
    "CheckBox": "case à cocher",
    "RadioButton": "bouton radio",
    "PopUpButton": "menu déroulant",
    "MenuButton": "bouton de menu",
    "MenuItem": "élément de menu",
    "MenuBarItem": "menu",
    "Menu": "menu",
    "MenuBar": "barre des menus",
    "Link": "lien",
    "Tab": "onglet",
    "TabGroup": "groupe d'onglets",
    "SegmentedControl": "sélecteur segmenté",
    "Slider": "curseur",
    "Stepper": "compteur",
    "Switch": "interrupteur",
    "Toggle": "interrupteur",
    "Toolbar": "barre d'outils",
    "DisclosureTriangle": "triangle de divulgation",
    "ColorWell": "sélecteur de couleur",
    "Incrementor": "compteur",
    "Handle": "poignée",
    "StaticText": "texte",
    "TextField": "champ de texte",
    "SecureTextField": "champ de texte sécurisé",
    "TextArea": "zone de texte",
    "SearchField": "champ de recherche",
    "Heading": "titre",
    "ComboBox": "liste modifiable",
    "Text": "texte",
    "WebArea": "contenu web",
    "Document": "document",
    "Image": "image",
    "Canvas": "zone graphique",
    "Video": "vidéo",
    "Chart": "graphique",
    "Window": "fenêtre",
    "Sheet": "feuille de dialogue",
    "Dialog": "boîte de dialogue",
    "Drawer": "tiroir",
    "Popover": "fenêtre contextuelle",
    "Group": "zone",
    "GenericElement": "zone",
    "List": "liste",
    "Table": "tableau",
    "Outline": "plan",
    "Row": "ligne",
    "Cell": "cellule",
    "ScrollArea": "zone de défilement",
    "SplitGroup": "zone divisée",
    "Unknown": "élément",
  ]

  public static func french(for role: String, subrole: String? = nil) -> String {
    let normalized = TargetClassifier.normalize(role)
    if let word = table[normalized] { return word }
    if let subrole, let word = table[TargetClassifier.normalize(subrole)] { return word }
    return "élément"
  }

  /// Roles whose French name is feminine, for state agreement
  /// ("case à cocher cochée", "bouton coché").
  private static let feminineRoles: Set<String> = [
    "CheckBox", "Toolbar", "Handle", "TextArea", "ComboBox", "Image", "Canvas",
    "Video", "Window", "Sheet", "Dialog", "Popover", "Group", "GenericElement",
    "List", "Row", "Cell", "ScrollArea", "SplitGroup", "MenuBar",
  ]

  public static func isFeminine(role: String, subrole: String? = nil) -> Bool {
    let normalized = TargetClassifier.normalize(role)
    if feminineRoles.contains(normalized) { return true }
    if let subrole, feminineRoles.contains(TargetClassifier.normalize(subrole)) { return true }
    return false
  }

  /// Appends the French feminine ending when needed.
  public static func agree(_ adjective: String, role: String, subrole: String? = nil) -> String {
    isFeminine(role: role, subrole: subrole) ? adjective + "e" : adjective
  }

  public static func capitalizedFrench(for role: String, subrole: String? = nil) -> String {
    french(for: role, subrole: subrole).capitalizedFirstLetter
  }
}

extension String {
  var capitalizedFirstLetter: String {
    guard let first else { return self }
    return first.uppercased() + dropFirst()
  }
}
