import CoreGraphics
import Foundation
import VocalAICore

/// Quelle touche unique déclenche « Où suis-je ? ».
enum AnnouncementKey: String, CaseIterable, Sendable {
  case rightOption = "rightOption"
  case function = "fn"

  var label: String {
    switch self {
    case .rightOption: return "⌥ droit"
    case .function: return "fn"
    }
  }
}

/// Persistent user preferences. Small on purpose.
@MainActor
final class Settings {
  static let shared = Settings()

  private let defaults = UserDefaults.standard

  private enum Key {
    static let detail = "vocalai.detail"
    static let voiceID = "vocalai.voiceID"
    static let ringEnabled = "vocalai.ring"
    static let visualEnabled = "vocalai.visual"
    static let didHintVoice = "vocalai.didHintVoice"
    static let engine = "vocalai.engine"
    static let kokoroSpeed = "vocalai.kokoroSpeed"
    static let translateEnglish = "vocalai.translateEnglish"
    static let activation = "vocalai.activation"
    static let announceChanges = "vocalai.announceChanges"
    static let earcons = "vocalai.earcons"
    static let speechRate = "vocalai.speechRate"
    static let announceKey = "vocalai.announceKey"
  }

  var detail: FastPathComposer.Detail {
    get {
      guard let raw = defaults.string(forKey: Key.detail),
        let value = FastPathComposer.Detail(rawValue: raw)
      else { return .court }
      return value
    }
    set { defaults.set(newValue.rawValue, forKey: Key.detail) }
  }

  var voiceIdentifier: String? {
    get { defaults.string(forKey: Key.voiceID) }
    set { defaults.set(newValue, forKey: Key.voiceID) }
  }

  var ringEnabled: Bool {
    get { defaults.object(forKey: Key.ringEnabled) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.ringEnabled) }
  }

  var visualEnabled: Bool {
    get { defaults.object(forKey: Key.visualEnabled) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.visualEnabled) }
  }

  var didHintVoice: Bool {
    get { defaults.bool(forKey: Key.didHintVoice) }
    set { defaults.set(newValue, forKey: Key.didHintVoice) }
  }

  var voiceEngine: VoiceEngine {
    get {
      guard let raw = defaults.string(forKey: Key.engine),
        let value = VoiceEngine(rawValue: raw)
      else { return .apple }
      return value
    }
    set { defaults.set(newValue.rawValue, forKey: Key.engine) }
  }

  /// Traduit automatiquement en français les phrases détectées comme anglaises.
  var translateEnglish: Bool {
    get { defaults.object(forKey: Key.translateEnglish) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.translateEnglish) }
  }

  var activationModifiers: ActivationModifiers {
    get {
      guard let raw = defaults.string(forKey: Key.activation),
        let value = ActivationModifiers(rawValue: raw)
      else { return .controlOption }
      return value
    }
    set { defaults.set(newValue.rawValue, forKey: Key.activation) }
  }

  /// 0.9 = plus lent et posé, 1.1 = plus vif.
  var kokoroSpeed: Double {
    get { speechRate }
    set { speechRate = newValue }
  }

  /// Vitesse commune aux deux moteurs (0,8 à 1,2).
  var speechRate: Double {
    get {
      let value = defaults.double(forKey: Key.speechRate)
      return value > 0 ? value : 1.0
    }
    set { defaults.set(newValue, forKey: Key.speechRate) }
  }

  /// Annonce les fenêtres et dialogues qui apparaissent.
  var announceChanges: Bool {
    get { defaults.object(forKey: Key.announceChanges) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.announceChanges) }
  }

  /// Petits sons d'état : écoute, arrêt.
  var earcons: Bool {
    get { defaults.object(forKey: Key.earcons) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.earcons) }
  }

  var announcementKey: AnnouncementKey {
    get {
      guard let raw = defaults.string(forKey: Key.announceKey),
        let value = AnnouncementKey(rawValue: raw)
      else { return .rightOption }
      return value
    }
    set { defaults.set(newValue.rawValue, forKey: Key.announceKey) }
  }
}
