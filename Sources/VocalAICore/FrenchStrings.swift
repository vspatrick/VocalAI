import Foundation

/// Every user-facing string lives here, in French, so the app cannot drift.
public enum FrenchStrings {
  public static let appName = "VocalAI"

  // Menu
  public static let menuHint = "Maintenir ⌃⌥ et pointer pour écouter"
  public static let menuDescribeWindow = "Décrire la fenêtre  ⌃⌥D"
  public static let menuRepeat = "Répéter la dernière description  ⌃⌥S"
  public static let menuDetails = "Mode détaillé"
  public static let menuVoice = "Voix française"
  public static let menuPermissions = "Autorisations"
  public static let menuAccessibility = "Accessibilité…"
  public static let menuScreenRecording = "Enregistrement de l'écran…"
  public static let menuStatus = "État du moteur"
  public static let menuQuit = "Quitter VocalAI"

  // States
  public static let stateListening = "À l'écoute"
  public static let stateThinking = "Je regarde…"
  public static let stateSpeaking = "Je parle"
  public static let stateIdle = "Prêt"

  // Permissions
  public static let permissionIntro = """
    VocalAI a besoin de deux autorisations pour lire ce qui est sous le curseur :
    • Accessibilité : pour nommer les boutons et les textes.
    • Enregistrement de l'écran : pour voir les images et les zones sans texte.
    Tout reste sur ce Mac.
    """
  public static let permissionMissingAccessibility =
    "L'autorisation Accessibilité manque. Ouvre Réglages Système, Confidentialité et sécurité, Accessibilité."
  public static let permissionMissingScreen =
    "L'autorisation Enregistrement de l'écran manque. Ouvre Réglages Système, Confidentialité et sécurité, Enregistrement de l'écran."
  public static let permissionRelaunch =
    "Autorisation accordée. Il faut relancer VocalAI pour qu'elle prenne effet."

  // Speech fallbacks
  public static let nothingHere = "Je ne vois rien de lisible ici."
  public static let emptyZone = "Cette zone ne contient pas de texte."
  public static let protectedZone = "Cette zone est protégée, je ne peux pas la lire."
  public static let visualUnavailable =
    "Le modèle local n'est pas disponible. Je peux seulement lire le texte."
  public static let englishLeak = "Je n'ai pas réussi à répondre en français."
  public static let voiceHint =
    "Pour une voix plus naturelle, télécharge une voix française améliorée dans Réglages Système, Accessibilité, Contenu énoncé."

  // Errors
  public static let captureFailed = "La capture de l'écran a échoué."
  public static let noScreen = "Je ne trouve pas l'écran sous le curseur."
}
