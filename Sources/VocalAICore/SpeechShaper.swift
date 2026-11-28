import Foundation

/// Turns generated or scraped text into something pleasant to hear in French.
public enum SpeechShaper {
  public static func shape(_ raw: String, maxChars: Int = 700) -> String {
    var text = raw

    // Markdown that models like to emit.
    text = text.replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(of: #"__(.+?)__"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(of: #"`([^`]*)`"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(
      of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(
      of: #"(?m)^\s{0,3}#{1,6}\s*"#, with: "", options: .regularExpression)
    text = text.replacingOccurrences(
      of: #"(?m)^\s*[-*•]\s+"#, with: "", options: .regularExpression)

    // Spoken punctuation.
    text = text.replacingOccurrences(of: " :", with: " :")
    text = text.replacingOccurrences(of: " ;", with: " ;")
    text = text.replacingOccurrences(of: #"\.{3,}"#, with: "…", options: .regularExpression)
    text = text.replacingOccurrences(of: #"[!?]{2,}"#, with: "!", options: .regularExpression)

    // Newlines become sentence breaks rather than pauses in the middle of one.
    text = text.replacingOccurrences(of: #"\n{2,}"#, with: ". ", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\n"#, with: " ", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)

    // Unbalanced quotes read badly; keep straight quotes, they are silent.
    text = text.replacingOccurrences(of: "« ", with: "« ")
    text = text.replacingOccurrences(of: " »", with: " »")

    if text.count > maxChars {
      let (head, _) = TextChunker.split(text, maxChars: maxChars)
      text = head
    }
    return text.ensuringFinalPeriod
  }

  /// Cheap French sanity check used to catch a model answering in English.
  public static func looksEnglish(_ text: String) -> Bool {
    let markers = [" the ", " and ", " this ", " that ", " with ", " from ", " your ", " you can "]
    let lowered = " " + text.lowercased() + " "
    let hits = markers.filter { lowered.contains($0) }.count
    return hits >= 2
  }
}
