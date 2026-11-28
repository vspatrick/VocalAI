import Foundation

/// Detects text that stops mid-sentence, which usually means the accessibility
/// tree split a paragraph into several nodes (bold words, links…).
public enum TextCompleteness {
  private static let terminators = CharacterSet(charactersIn: ".!?…:;»\"')]}")
  private static let connectors: Set<String> = [
    "que", "qu'", "de", "du", "des", "la", "le", "les", "un", "une", "et", "ou",
    "à", "au", "aux", "pour", "avec", "dans", "sur", "par", "qui", "dont", "où",
    "est", "sont", "ce", "cette", "ces", "il", "elle", "on", "nous", "vous",
    "ils", "elles", "ne", "pas", "plus", "très", "tout", "tous", "the", "and",
    "of", "to", "that", "with", "for",
  ]

  /// True when the text stops mid-sentence rather than after punctuation.
  /// Requires prose-like text, so headings and labels are left alone.
  public static func looksTruncated(_ text: String, minimumLength: Int = 12) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= minimumLength, let last = trimmed.unicodeScalars.last else {
      return false
    }
    guard !terminators.contains(last) else { return false }

    let words = trimmed.split(whereSeparator: { $0.isWhitespace })
    guard let lastWord = words.last?.lowercased() else { return false }
    if connectors.contains(lastWord) { return true }
    return words.count >= 6
  }
}
