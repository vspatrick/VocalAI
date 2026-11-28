import Foundation
import FoundationModels
import Translation

/// English → French, on device. Tries the system Translation framework first
/// (instant, needs the language pack installed), then the local model.
@MainActor
final class TranslationService {
  static let shared = TranslationService()

  private var session: TranslationSession?
  private var pairStatus: LanguageAvailability.Status?
  private var cache: [String: String] = [:]

  func french(for text: String) async -> String? {
    if let cached = cache[text] { return cached }

    if let translated = await appleTranslation(text) {
      remember(translated, for: text)
      return translated
    }
    if let translated = await modelTranslation(text) {
      remember(translated, for: text)
      return translated
    }
    return nil
  }

  private func remember(_ translated: String, for original: String) {
    if cache.count > 40 { cache.removeAll() }
    cache[original] = translated
  }

  /// Loads the translation session ahead of the first real use, so the first
  /// English sentence does not wait ~3.5 s for setup.
  func prewarm() async {
    guard pairStatus == nil || pairStatus == .installed else { return }
    _ = await appleTranslation("Hello.")
  }

  private func appleTranslation(_ text: String) async -> String? {
    let source = Locale.Language(identifier: "en")
    let target = Locale.Language(identifier: "fr")

    if pairStatus == nil {
      pairStatus = await LanguageAvailability().status(from: source, to: target)
    }
    guard pairStatus == .installed else { return nil }

    do {
      if session == nil {
        session = TranslationSession(installedSource: source, target: target)
      }
      guard let session else { return nil }
      let response = try await session.translate(text)
      let result = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
      return result.isEmpty ? nil : result
    } catch {
      return nil
    }
  }

  private func modelTranslation(_ text: String) async -> String? {
    guard SystemLanguageModel.default.isAvailable else { return nil }

    let instructions = Instructions(
      """
      Tu es un traducteur professionnel de l'anglais vers le français. \
      Tu traduis fidèlement, sans ajouter d'information. \
      Tu réponds uniquement par la traduction, sans guillemets ni commentaire.
      """)
    let session = LanguageModelSession(model: .default, instructions: instructions)

    do {
      let response = try await session.respond(to: "Traduis en français :\n\(text)")
      let result = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
      return result.isEmpty ? nil : result
    } catch {
      return nil
    }
  }
}
