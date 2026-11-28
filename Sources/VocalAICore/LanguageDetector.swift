import Foundation
import NaturalLanguage

/// Decides whether a chunk of text should be routed through translation.
/// Only full sentences are considered, so button labels such as "Save" or
/// "Cancel" keep their original wording and stay findable on screen.
public enum LanguageDetector {
  public static func isEnglish(_ text: String, minimumLength: Int = 20) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= minimumLength else { return false }
    guard trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
      return false
    }

    let recognizer = NLLanguageRecognizer()
    recognizer.processString(trimmed)
    guard recognizer.dominantLanguage == .english else { return false }

    let confidence = recognizer.languageHypotheses(withMaximum: 2)[.english] ?? 0
    return confidence >= 0.55
  }
}
