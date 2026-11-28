import Foundation

/// Splits long text into speakable chunks on sentence boundaries.
public enum TextChunker {
  public static func split(_ text: String, maxChars: Int) -> (head: String, tail: String?) {
    let clean = text.replacingOccurrences(of: "\n", with: " ").collapsedSpaces
    guard clean.count > maxChars else { return (clean, nil) }

    let limit = clean.index(clean.startIndex, offsetBy: maxChars)
    let prefix = clean[clean.startIndex..<limit]

    // Prefer the last sentence end inside the window.
    for terminator in [". ", "! ", "? ", "; "] {
      if let range = prefix.range(of: terminator, options: .backwards) {
        let head = String(clean[clean.startIndex..<range.upperBound]).trimmed
        let tail = String(clean[range.upperBound...]).trimmed
        if !head.isEmpty {
          return (head, tail.isEmpty ? nil : tail)
        }
      }
    }
    // Otherwise fall back to the last word boundary.
    if let space = prefix.range(of: " ", options: .backwards) {
      let head = String(clean[clean.startIndex..<space.lowerBound]).trimmed
      let tail = String(clean[space.upperBound...]).trimmed
      if !head.isEmpty {
        return (head + "…", tail.isEmpty ? nil : tail)
      }
    }
    return (String(prefix) + "…", String(clean[limit...]).trimmed)
  }
}

/// Builds French sentences straight from the accessibility tree, with no model.
/// Whatever it cannot know for sure, it does not claim.
public struct FastPathComposer: Sendable {
  public enum Detail: String, Sendable, CaseIterable {
    case court
    case detaille
  }

  public struct Result: Sendable, Equatable {
    public var text: String
    public var continuation: String?
    public var preferVisual: Bool

    public init(text: String, continuation: String? = nil, preferVisual: Bool = false) {
      self.text = text
      self.continuation = continuation
      self.preferVisual = preferVisual
    }
  }

  private let maxChars: Int

  public init(maxChars: Int = 240) {
    self.maxChars = maxChars
  }

  public func compose(_ target: PointerTarget, detail: Detail) -> Result? {
    switch target.kind {
    case .text:
      if TargetClassifier.isTextInput(target.role) {
        return composeField(target)
      }
      return composeText(target, detail: detail)
    case .control:
      return composeControl(target, detail: detail)
    case .window:
      return composeWindow(target, detail: detail)
    case .image:
      return composeImage(target)
    case .unknown:
      return composeUnknown(target)
    }
  }

  // MARK: - Text

  /// Text fields are described as fields: label, required, error, value.
  private func composeField(_ target: PointerTarget) -> Result {
    let roleWord = RoleVocabulary.french(for: target.role, subrole: target.subrole)
    var sentence = roleWord.capitalizedFirstLetter
    if let label = target.bestLabel {
      sentence += " « \(label.clipped(to: 80)) »"
    }

    var states: [String] = []
    if target.isRequired { states.append("obligatoire") }
    if !target.isEnabled { states.append("grisé") }
    if target.isInvalid { states.append("en erreur") }

    if let value = target.value?.trimmedOrNil, !value.isEmpty {
      states.append("contient « \(value.clipped(to: 80)) »")
    } else if let placeholder = target.placeholder?.trimmedOrNil {
      states.append("vide, exemple « \(placeholder.clipped(to: 60)) »")
    } else {
      states.append("vide")
    }

    sentence += " : " + states.joined(separator: ", ") + "."
    return Result(text: sentence, preferVisual: false)
  }

  private func composeText(_ target: PointerTarget, detail: Detail) -> Result? {
    guard let raw = target.textContent ?? target.help ?? target.descriptionText else {
      return nil
    }
    let limit = detail == .detaille ? maxChars * 2 : maxChars
    let (head, tail) = TextChunker.split(raw, maxChars: limit)
    guard !head.isEmpty else { return nil }
    return Result(text: head, continuation: tail, preferVisual: false)
  }

  // MARK: - Controls

  private func composeControl(_ target: PointerTarget, detail: Detail) -> Result {
    let roleWord = RoleVocabulary.french(for: target.role, subrole: target.subrole)
    var sentence = roleWord.capitalizedFirstLetter

    if let label = target.bestLabel {
      sentence += " « \(label.clipped(to: 90)) »"
    }
    sentence += stateSuffix(for: target)
    sentence += "."

    let hasFunction = [target.help, target.descriptionText]
      .compactMap { $0?.trimmedOrNil }
      .contains { $0 != target.bestLabel && $0.count > 3 }

    if detail == .detaille, let explanation = functionHint(for: target) {
      sentence += " " + explanation.ensuringFinalPeriod
    }

    // In brief mode we speak instantly; only the detailed mode spends a model
    // call to guess what an unlabelled control does.
    let preferVisual = !hasFunction && detail == .detaille
    return Result(text: sentence, preferVisual: preferVisual)
  }

  private func stateSuffix(for target: PointerTarget) -> String {
    var parts: [String] = []
    let role = TargetClassifier.normalize(target.role)

    if !target.isEnabled {
      parts.append(RoleVocabulary.agree("grisé", role: target.role, subrole: target.subrole))
    }

    switch role {
    case "CheckBox", "RadioButton", "Switch", "Toggle":
      if let state = booleanState(target.value) {
        let adjective = state ? "coché" : "non coché"
        parts.append(RoleVocabulary.agree(adjective, role: target.role, subrole: target.subrole))
      }
    case "Slider", "Stepper", "Incrementor":
      if let value = target.value?.trimmedOrNil, value.count <= 12 {
        parts.append("valeur \(value)")
      }
    case "PopUpButton", "ComboBox":
      if let value = target.value?.trimmedOrNil, value.count <= 40 {
        parts.append("sélection \(value)")
      }
    case "Tab":
      if booleanState(target.value) == true {
        parts.append(
          RoleVocabulary.agree("sélectionné", role: target.role, subrole: target.subrole))
      }
    default:
      break
    }

    guard !parts.isEmpty else { return "" }
    return ", " + parts.joined(separator: ", ")
  }

  private func booleanState(_ value: String?) -> Bool? {
    guard let raw = value?.trimmedOrNil?.lowercased() else { return nil }
    switch raw {
    case "1", "true", "on", "oui", "yes", "checked": return true
    case "0", "false", "off", "non", "no", "unchecked": return false
    default: return nil
    }
  }

  private func functionHint(for target: PointerTarget) -> String? {
    if let help = target.help?.trimmedOrNil, help.count > 3 {
      return help
    }
    if let description = target.descriptionText?.trimmedOrNil,
      description.count > 3,
      description != target.bestLabel
    {
      return description
    }
    return nil
  }

  // MARK: - Window

  private func composeWindow(_ target: PointerTarget, detail: Detail) -> Result {
    var sentence = "Fenêtre"
    if let title = target.windowTitle?.trimmedOrNil ?? target.title?.trimmedOrNil {
      sentence += " « \(title.clipped(to: 80)) »"
    }
    if let app = target.appName?.trimmedOrNil {
      sentence += " de \(app)"
    }
    sentence += "."

    if detail == .detaille {
      if let summary = childrenSummary(target.children) {
        sentence += " On y trouve \(summary)."
      } else if let label = target.bestLabel {
        sentence += " \(label.ensuringFinalPeriod)"
      }
    }
    return Result(text: sentence, preferVisual: target.children.isEmpty)
  }

  private func childrenSummary(_ children: [PointerChild]) -> String? {
    var seen = Set<String>()
    var described: [String] = []
    for child in children {
      let roleWord = RoleVocabulary.french(for: child.role).lowercased()
      guard roleWord != "élément" else { continue }
      let name = [child.title, child.descriptionText]
        .compactMap { $0?.trimmedOrNil }
        .first { $0.count <= 60 }
      let phrase = name.map { "un \(roleWord) « \($0) »" } ?? "un \(roleWord)"
      guard seen.insert(phrase).inserted else { continue }
      described.append(phrase)
      if described.count == 5 { break }
    }
    guard !described.isEmpty else { return nil }
    if described.count == 1 { return described[0] }
    let head = described.dropLast().joined(separator: ", ")
    return head + " et " + described.last!
  }

  // MARK: - Images and unknowns

  private func composeImage(_ target: PointerTarget) -> Result {
    var sentence = "Image"
    if let label = target.bestLabel {
      sentence += " « \(label.clipped(to: 90)) »"
    }
    sentence += "."
    return Result(text: sentence, preferVisual: true)
  }

  private func composeUnknown(_ target: PointerTarget) -> Result {
    let roleWord = RoleVocabulary.french(for: target.role, subrole: target.subrole)
    if let label = target.bestLabel {
      return Result(
        text: "\(roleWord.capitalizedFirstLetter) « \(label.clipped(to: 90)) ».", preferVisual: true
      )
    }
    return Result(text: "Zone sans texte accessible.", preferVisual: true)
  }
}

// MARK: - Small string helpers

extension String {
  var collapsedSpaces: String {
    replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var trimmed: String {
    trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func clipped(to limit: Int) -> String {
    guard count > limit else { return self }
    let end = index(startIndex, offsetBy: limit)
    return String(self[..<end]).trimmed + "…"
  }

  var ensuringFinalPeriod: String {
    guard let last else { return self }
    if ".!?…".contains(last) { return self }
    return self + "."
  }
}
