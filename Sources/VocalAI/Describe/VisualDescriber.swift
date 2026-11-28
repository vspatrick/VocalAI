import CoreGraphics
import Foundation
import FoundationModels
import VocalAICore

/// Describes pixels with the system model. Everything stays on the Mac.
@MainActor
final class VisualDescriber {
  enum Availability: Equatable {
    case ready
    case unavailable(String)
  }

  func availability() -> Availability {
    if SystemLanguageModel.default.isAvailable {
      return .ready
    }
    return .unavailable(
      "Le modèle local n'est pas disponible. Active Apple Intelligence dans Réglages Système pour décrire les images."
    )
  }

  /// Streams sentences to `onSentence` as soon as they are complete, so the
  /// voice starts before the model has finished thinking.
  func describe(
    image: CGImage,
    hint: String,
    detailed: Bool,
    forceFrench: Bool = false,
    onSentence: ((String) -> Void)? = nil
  ) async throws -> String {
    let instructions = Instructions(Self.instructions(detailed: detailed, forceFrench: forceFrench))
    let session = LanguageModelSession(
      model: SystemLanguageModel.default,
      instructions: instructions
    )
    let options = GenerationOptions(
      temperature: 0.3,
      maximumResponseTokens: detailed ? 200 : 100
    )

    let stream = session.streamResponse(options: options) {
      Attachment(image).label("zone de l'écran sous le curseur")
      Self.question(hint: hint)
    }

    var latest = ""
    var emitted = 0
    var streamingAllowed = true

    for try await snapshot in stream {
      latest = snapshot.content
      if Task.isCancelled { break }
      guard streamingAllowed, let onSentence else { continue }
      if SpeechShaper.looksEnglish(latest) {
        streamingAllowed = false
        continue
      }
      let pending = String(latest.dropFirst(emitted))
      if let cut = Self.lastSentenceBoundary(in: pending) {
        let sentence = String(pending.prefix(cut)).trimmingCharacters(in: .whitespacesAndNewlines)
        emitted += cut
        if !sentence.isEmpty { onSentence(sentence) }
      }
    }

    return latest
  }

  private static func question(hint: String) -> String {
    let trimmed = hint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return "Décris cette zone de l'écran."
    }
    return """
      Décris cette zone de l'écran. Le nom accessible de l'élément survolé est « \(trimmed) » ; \
      ne le mentionne pas s'il ne correspond pas à ce que tu vois.
      """
  }

  private static func instructions(detailed: Bool, forceFrench: Bool) -> String {
    var text = """
      Tu es VocalAI, un lecteur d'écran pour une personne qui ne regarde pas son écran. \
      Tu décris à voix haute, en français, la zone de l'écran montrée dans l'image. \
      Tu ne vois que cette zone : n'invente rien en dehors. \
      Si c'est un bouton ou un contrôle, dis son nom puis son effet seulement s'il est visible ou écrit. \
      Si c'est du texte, dis l'essentiel du texte. \
      Si c'est une image ou un graphique, décris ce qu'on y voit. \
      Ne commente pas ce qui manque, ne dis jamais que tu vas agir, tu ne donnes pas de conseil. \
      Tu réponds toujours en français, même si le texte visible est dans une autre langue.
      """
    text +=
      detailed
      ? " Réponds en quatre phrases au maximum."
      : " Réponds en deux phrases au maximum."
    if forceFrench {
      text +=
        " Ta réponse précédente n'était pas en français. Réponds uniquement en français, sans aucune phrase en anglais."
    }
    return text
  }

  /// Index just after the last finished sentence in `text`.
  private static func lastSentenceBoundary(in text: String) -> Int? {
    var last: Int?
    for terminator in [". ", "! ", "? ", "… "] {
      var searchStart = text.startIndex
      while let range = text.range(of: terminator, range: searchStart..<text.endIndex) {
        let index = text.distance(from: text.startIndex, to: range.upperBound)
        last = max(last ?? 0, index)
        searchStart = range.upperBound
      }
    }
    return last
  }
}
