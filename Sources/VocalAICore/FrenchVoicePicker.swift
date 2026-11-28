import Foundation

public struct VoiceInfo: Sendable, Equatable {
  public var id: String
  public var name: String
  public var language: String
  /// 1 = standard, 2 = améliorée, 3 = premium.
  public var quality: Int

  public init(id: String, name: String, language: String, quality: Int) {
    self.id = id
    self.name = name
    self.language = language
    self.quality = quality
  }
}

/// Chooses the best installed French voice: premium first, then enhanced,
/// then France before Canada.
public enum FrenchVoicePicker {
  public static func frenchVoices(_ voices: [VoiceInfo]) -> [VoiceInfo] {
    voices.filter { $0.language.lowercased().hasPrefix("fr") }
  }

  public static func best(in voices: [VoiceInfo]) -> VoiceInfo? {
    frenchVoices(voices).max { lhs, rhs in
      if lhs.quality != rhs.quality { return lhs.quality < rhs.quality }
      let lhsFR = lhs.language.lowercased().hasPrefix("fr-fr")
      let rhsFR = rhs.language.lowercased().hasPrefix("fr-fr")
      if lhsFR != rhsFR { return !lhsFR }
      return lhs.name.localizedCompare(rhs.name) == .orderedAscending
    }
  }

  public static func sorted(in voices: [VoiceInfo]) -> [VoiceInfo] {
    frenchVoices(voices).sorted { lhs, rhs in
      if lhs.quality != rhs.quality { return lhs.quality > rhs.quality }
      return lhs.name.localizedCompare(rhs.name) == .orderedAscending
    }
  }

  public static func needsBetterVoice(_ voices: [VoiceInfo]) -> Bool {
    guard let best = best(in: voices) else { return true }
    return best.quality < 2
  }
}
