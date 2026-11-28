import CoreGraphics
import XCTest

@testable import VocalAICore

final class TargetClassifierTests: XCTestCase {
  func testTextRoles() {
    for role in ["AXStaticText", "AXTextField", "AXTextArea", "AXSearchField", "AXHeading"] {
      XCTAssertEqual(
        TargetClassifier.kind(role: role, subrole: nil, hasText: true),
        .text,
        role
      )
    }
  }

  func testControlRoles() {
    for role in [
      "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXLink", "AXTab", "AXMenuItem",
    ] {
      XCTAssertEqual(
        TargetClassifier.kind(role: role, subrole: nil, hasText: true),
        .control,
        role
      )
    }
  }

  func testImageAndGroup() {
    XCTAssertEqual(TargetClassifier.kind(role: "AXImage", subrole: nil, hasText: false), .image)
    XCTAssertEqual(
      TargetClassifier.kind(role: "AXGroup", subrole: nil, hasText: false, childCount: 0), .image)
    XCTAssertEqual(
      TargetClassifier.kind(role: "AXGroup", subrole: nil, hasText: false, childCount: 4), .unknown)
  }

  func testWindow() {
    XCTAssertEqual(TargetClassifier.kind(role: "AXWindow", subrole: nil, hasText: true), .window)
  }

  func testPressableFallback() {
    XCTAssertEqual(
      TargetClassifier.kind(
        role: "AXCustomThing", subrole: nil, hasText: false, actions: ["AXPress"]),
      .control
    )
  }

  func testNormalize() {
    XCTAssertEqual(TargetClassifier.normalize("AXButton"), "Button")
    XCTAssertEqual(TargetClassifier.normalize("Button"), "Button")
  }
}

final class RoleVocabularyTests: XCTestCase {
  func testKnownRoles() {
    XCTAssertEqual(RoleVocabulary.french(for: "AXButton"), "bouton")
    XCTAssertEqual(RoleVocabulary.french(for: "AXCheckBox"), "case à cocher")
    XCTAssertEqual(RoleVocabulary.french(for: "AXTextField"), "champ de texte")
    XCTAssertEqual(RoleVocabulary.french(for: "AXImage"), "image")
    XCTAssertEqual(RoleVocabulary.capitalizedFrench(for: "AXButton"), "Bouton")
  }

  func testUnknownRoleIsFrench() {
    XCTAssertEqual(RoleVocabulary.french(for: "AXSomethingNew"), "élément")
  }
}

final class FastPathComposerTests: XCTestCase {
  let composer = FastPathComposer()

  func testButtonIsNamedWithoutInventingAFunction() {
    let target = PointerTarget(
      role: "AXButton",
      title: "Enregistrer",
      isEnabled: true,
      frame: PointerRect(x: 10, y: 10, width: 80, height: 24),
      kind: .control
    )
    let result = composer.compose(target, detail: .court)
    XCTAssertEqual(result?.text, "Bouton « Enregistrer ».")
  }

  func testButtonWithHelpExplainsItInDetailedMode() {
    let target = PointerTarget(
      role: "AXButton",
      title: "Fermer",
      help: "Ferme la fenêtre active",
      kind: .control
    )
    let result = composer.compose(target, detail: .detaille)
    XCTAssertEqual(result?.text, "Bouton « Fermer ». Ferme la fenêtre active.")
  }

  func testDisabledCheckboxState() {
    let target = PointerTarget(
      role: "AXCheckBox",
      title: "Afficher les fichiers cachés",
      value: "0",
      isEnabled: false,
      kind: .control
    )
    let result = composer.compose(target, detail: .court)
    XCTAssertEqual(
      result?.text, "Case à cocher « Afficher les fichiers cachés », grisée, non cochée.")
  }

  func testCheckedCheckbox() {
    let target = PointerTarget(role: "AXCheckBox", title: "Sons", value: "1", kind: .control)
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text, "Case à cocher « Sons », cochée.")
  }

  func testSwitchGenderAgreement() {
    let target = PointerTarget(role: "AXSwitch", title: "Mode avion", value: "0", kind: .control)
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text, "Interrupteur « Mode avion », non coché.")
  }

  func testLink() {
    let target = PointerTarget(role: "AXLink", title: "Conditions générales", kind: .control)
    XCTAssertEqual(composer.compose(target, detail: .court)?.text, "Lien « Conditions générales ».")
  }

  func testTextIsReadPlainly() {
    let target = PointerTarget(
      role: "AXStaticText",
      value: "Le prix total est de 42 euros.",
      kind: .text
    )
    XCTAssertEqual(composer.compose(target, detail: .court)?.text, "Le prix total est de 42 euros.")
  }

  func testLongTextIsChunked() {
    let words = Array(repeating: "mot", count: 200).joined(separator: " ")
    let target = PointerTarget(role: "AXTextArea", value: words, kind: .text)
    let result = composer.compose(target, detail: .court)
    XCTAssertNotNil(result)
    XCTAssertLessThanOrEqual(result!.text.count, 245)
    XCTAssertNotNil(result!.continuation)
    XCTAssertFalse(result!.text.contains("  "))
  }

  func testWindowSummaryListsChildren() {
    let target = PointerTarget(
      role: "AXWindow",
      title: "Réglages",
      appName: "Safari",
      children: [
        PointerChild(role: "AXButton", title: "Actualiser"),
        PointerChild(role: "AXTextField", title: "Rechercher"),
      ],
      kind: .window
    )
    let result = composer.compose(target, detail: .detaille)
    XCTAssertEqual(
      result?.text,
      "Fenêtre « Réglages » de Safari. On y trouve un bouton « Actualiser » et un champ de texte « Rechercher »."
    )
  }

  func testImageWantsVisualDetail() {
    let target = PointerTarget(role: "AXImage", title: "Photo de couverture", kind: .image)
    let result = composer.compose(target, detail: .court)
    XCTAssertTrue(result!.preferVisual)
    XCTAssertEqual(result?.text, "Image « Photo de couverture ».")
  }

  func testIconOnlyButtonPrefersVisualInDetailedMode() {
    let target = PointerTarget(
      role: "AXButton", frame: PointerRect(x: 0, y: 0, width: 20, height: 20), kind: .control)
    let brief = composer.compose(target, detail: .court)
    XCTAssertEqual(brief?.text, "Bouton.")
    XCTAssertFalse(brief!.preferVisual)

    let detailed = composer.compose(target, detail: .detaille)
    XCTAssertTrue(detailed!.preferVisual)
  }

  func testTextWithoutContentReturnsNil() {
    let target = PointerTarget(role: "AXStaticText", kind: .text)
    XCTAssertNil(composer.compose(target, detail: .court))
  }

  func testAllOutputIsFrench() {
    let targets: [PointerTarget] = [
      PointerTarget(role: "AXButton", title: "OK", kind: .control),
      PointerTarget(role: "AXLink", title: "Aide", kind: .control),
      PointerTarget(role: "AXWindow", title: "Fenêtre", kind: .window),
      PointerTarget(role: "AXImage", kind: .image),
    ]
    for target in targets {
      guard let text = composer.compose(target, detail: .detaille)?.text else {
        XCTFail("pas de texte pour \(target.role)")
        continue
      }
      XCTAssertFalse(SpeechShaper.looksEnglish(text), text)
      XCTAssertTrue(text.contains("«") == text.contains("»"), text)
    }
  }
}

final class TextChunkerTests: XCTestCase {
  func testShortTextIsUntouched() {
    let (head, tail) = TextChunker.split("Bonjour tout le monde.", maxChars: 100)
    XCTAssertEqual(head, "Bonjour tout le monde.")
    XCTAssertNil(tail)
  }

  func testSplitsOnSentenceBoundary() {
    let text = "Première phrase. Deuxième phrase qui est plus longue."
    let (head, tail) = TextChunker.split(text, maxChars: 20)
    XCTAssertEqual(head, "Première phrase.")
    XCTAssertEqual(tail, "Deuxième phrase qui est plus longue.")
  }

  func testFallsBackToWords() {
    let text = "un deux trois quatre cinq six sept huit"
    let (head, tail) = TextChunker.split(text, maxChars: 15)
    XCTAssertFalse(head.isEmpty)
    XCTAssertFalse(tail!.isEmpty)
    XCTAssertTrue(head.hasSuffix("…"))
  }
}

final class CursorRegionTests: XCTestCase {
  func testAccessibilityPointFlip() {
    let point = CursorRegion.accessibilityPoint(
      fromAppKit: CGPoint(x: 100, y: 900), primaryHeight: 1000)
    XCTAssertEqual(point, CGPoint(x: 100, y: 100))
  }

  func testRectFlip() {
    let rect = CursorRegion.appKitRect(
      fromAccessibility: CGRect(x: 10, y: 20, width: 100, height: 50),
      primaryHeight: 1000
    )
    XCTAssertEqual(rect, CGRect(x: 10, y: 930, width: 100, height: 50))
  }

  func testDisplayContainingPoint() {
    let screens = [
      ScreenGeometry(frame: PointerRect(x: 0, y: 0, width: 1440, height: 900), scale: 2),
      ScreenGeometry(frame: PointerRect(x: 1440, y: 0, width: 1920, height: 1080), scale: 1),
    ]
    XCTAssertEqual(CursorRegion.displayIndex(for: CGPoint(x: 10, y: 10), screens: screens), 0)
    XCTAssertEqual(CursorRegion.displayIndex(for: CGPoint(x: 2000, y: 500), screens: screens), 1)
  }

  func testNearestDisplayForOffscreenPoint() {
    let screens = [
      ScreenGeometry(frame: PointerRect(x: 0, y: 0, width: 800, height: 600), scale: 1)
    ]
    XCTAssertEqual(CursorRegion.displayIndex(for: CGPoint(x: 2000, y: 2000), screens: screens), 0)
  }

  func testRegionClampsAtEdges() {
    let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let region = CursorRegion.region(
      around: CGPoint(x: 5, y: 5), size: CGSize(width: 200, height: 100), in: frame)
    XCTAssertEqual(region, CGRect(x: 0, y: 0, width: 200, height: 100))

    let other = CursorRegion.region(
      around: CGPoint(x: 999, y: 799), size: CGSize(width: 200, height: 100), in: frame)
    XCTAssertEqual(other, CGRect(x: 800, y: 700, width: 200, height: 100))
  }

  func testPixelRectUsesDisplayOriginAndScale() {
    let display = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    let rect = CGRect(x: 1540, y: 100, width: 200, height: 50)
    let pixels = CursorRegion.pixelRect(for: rect, displayFrame: display, scale: 2)
    XCTAssertEqual(pixels, CGRect(x: 200, y: 200, width: 400, height: 100))
  }

  func testClampKeepsRectInsideImage() {
    let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
    let clamped = CursorRegion.clamp(CGRect(x: 90, y: 90, width: 40, height: 40), to: bounds)
    XCTAssertEqual(clamped, CGRect(x: 90, y: 90, width: 10, height: 10))
  }
}

final class ParagraphExtractorTests: XCTestCase {
  func testPicksNearestLine() {
    let lines = [
      TextLine(text: "Titre", rect: PointerRect(x: 0, y: 0, width: 100, height: 20)),
      TextLine(
        text: "Paragraphe au milieu", rect: PointerRect(x: 0, y: 40, width: 200, height: 20)),
      TextLine(
        text: "Note de bas de page", rect: PointerRect(x: 0, y: 400, width: 200, height: 20)),
    ]
    let text = ParagraphExtractor.nearestParagraph(
      lines: lines,
      cursor: CGPoint(x: 10, y: 48),
      maxChars: 200
    )
    XCTAssertEqual(text, "Titre Paragraphe au milieu")
  }

  func testRespectsCharLimit() {
    let lines = (0..<10).map {
      TextLine(
        text: String(repeating: "mot ", count: 10),
        rect: PointerRect(x: 0, y: Double($0) * 20, width: 100, height: 18)
      )
    }
    let text = ParagraphExtractor.nearestParagraph(lines: lines, cursor: .zero, maxChars: 60)
    XCTAssertNotNil(text)
    XCTAssertLessThanOrEqual(text!.count, 70)
  }

  func testEmptyInput() {
    XCTAssertNil(ParagraphExtractor.nearestParagraph(lines: [], cursor: .zero, maxChars: 100))
  }
}

final class TargetDeduplicatorTests: XCTestCase {
  func testRepeatsAreSuppressed() {
    var dedup = TargetDeduplicator()
    let key = TargetDeduplicator.Key(role: "Button", title: "OK", value: "", frameKey: "0,0,10,10")
    XCTAssertTrue(dedup.shouldDescribe(key))
    XCTAssertFalse(dedup.shouldDescribe(key))
    dedup.reset()
    XCTAssertTrue(dedup.shouldDescribe(key))
  }

  func testCapacityEvictsOldest() {
    var dedup = TargetDeduplicator(capacity: 2)
    let a = TargetDeduplicator.Key(role: "A", title: "a", value: "", frameKey: "1")
    let b = TargetDeduplicator.Key(role: "B", title: "b", value: "", frameKey: "2")
    let c = TargetDeduplicator.Key(role: "C", title: "c", value: "", frameKey: "3")
    XCTAssertTrue(dedup.shouldDescribe(a))
    XCTAssertTrue(dedup.shouldDescribe(b))
    XCTAssertTrue(dedup.shouldDescribe(c))
    XCTAssertTrue(dedup.shouldDescribe(a))
  }
}

final class FrenchVoicePickerTests: XCTestCase {
  func testPrefersPremiumFrench() {
    let voices = [
      VoiceInfo(id: "a", name: "Amélie", language: "fr-CA", quality: 2),
      VoiceInfo(id: "b", name: "Thomas", language: "fr-FR", quality: 3),
      VoiceInfo(id: "c", name: "Samantha", language: "en-US", quality: 3),
    ]
    XCTAssertEqual(FrenchVoicePicker.best(in: voices)?.id, "b")
  }

  func testFallsBackToCanada() {
    let voices = [VoiceInfo(id: "a", name: "Amélie", language: "fr-CA", quality: 1)]
    XCTAssertEqual(FrenchVoicePicker.best(in: voices)?.id, "a")
  }

  func testNoFrenchVoice() {
    let voices = [VoiceInfo(id: "c", name: "Samantha", language: "en-US", quality: 3)]
    XCTAssertNil(FrenchVoicePicker.best(in: voices))
    XCTAssertTrue(FrenchVoicePicker.needsBetterVoice(voices))
  }

  func testNeedsBetterVoiceOnlyBelowEnhanced() {
    XCTAssertTrue(
      FrenchVoicePicker.needsBetterVoice([
        VoiceInfo(id: "a", name: "A", language: "fr-FR", quality: 1)
      ]))
    XCTAssertFalse(
      FrenchVoicePicker.needsBetterVoice([
        VoiceInfo(id: "a", name: "A", language: "fr-FR", quality: 2)
      ]))
  }
}

final class SpeechShaperTests: XCTestCase {
  func testStripsMarkdown() {
    let shaped = SpeechShaper.shape("**Important** : voir le [lien](https://example.com).")
    XCTAssertEqual(shaped, "Important : voir le lien.")
  }

  func testAddsFinalPeriod() {
    XCTAssertEqual(SpeechShaper.shape("Bonjour"), "Bonjour.")
  }

  func testCollapsesNewlines() {
    XCTAssertEqual(SpeechShaper.shape("Ligne un\nLigne deux"), "Ligne un Ligne deux.")
  }

  func testDetectsEnglish() {
    XCTAssertTrue(
      SpeechShaper.looksEnglish("This is the button and this is the menu with your options."))
    XCTAssertFalse(SpeechShaper.looksEnglish("Ceci est le bouton et voici le menu."))
  }

  func testTruncatesLongText() {
    let long = String(repeating: "Phrase courte. ", count: 200)
    XCTAssertLessThanOrEqual(SpeechShaper.shape(long, maxChars: 100).count, 120)
  }
}

final class FrenchStringsTests: XCTestCase {
  func testNoEnglishLeaksInUIStrings() {
    let strings = [
      FrenchStrings.menuHint, FrenchStrings.menuDescribeWindow, FrenchStrings.menuRepeat,
      FrenchStrings.menuDetails, FrenchStrings.menuVoice, FrenchStrings.menuPermissions,
      FrenchStrings.menuQuit, FrenchStrings.nothingHere, FrenchStrings.emptyZone,
      FrenchStrings.protectedZone, FrenchStrings.visualUnavailable,
      FrenchStrings.captureFailed, FrenchStrings.noScreen,
    ]
    for string in strings {
      XCTAssertFalse(SpeechShaper.looksEnglish(string), string)
    }
  }
}

final class LanguageDetectorTests: XCTestCase {
  func testDetectsEnglishSentence() {
    XCTAssertTrue(
      LanguageDetector.isEnglish(
        "The quick brown fox jumps over the lazy dog and keeps running away.")
    )
  }

  func testIgnoresFrenchSentence() {
    XCTAssertFalse(
      LanguageDetector.isEnglish(
        "Le renard brun rapide saute par-dessus le chien paresseux du voisin.")
    )
  }

  func testIgnoresShortLabels() {
    XCTAssertFalse(LanguageDetector.isEnglish("Save"))
    XCTAssertFalse(LanguageDetector.isEnglish("Cancel"))
  }

  func testIgnoresNumbers() {
    XCTAssertFalse(LanguageDetector.isEnglish("1234 5678 9012 3456"))
  }
}

final class ActivationModifiersTests: XCTestCase {
  func testLabels() {
    XCTAssertEqual(ActivationModifiers.controlOption.label, "⌃⌥")
    XCTAssertEqual(ActivationModifiers.controlShift.label, "⌃⇧")
    XCTAssertEqual(ActivationModifiers.optionShift.label, "⌥⇧")
    XCTAssertEqual(ActivationModifiers.option.label, "⌥")
    XCTAssertEqual(ActivationModifiers.control.label, "⌃")
  }

  func testEventFlags() {
    XCTAssertEqual(ActivationModifiers.controlOption.eventFlags, [.maskControl, .maskAlternate])
    XCTAssertEqual(ActivationModifiers.option.eventFlags, [.maskAlternate])
    XCTAssertEqual(ActivationModifiers.controlShift.eventFlags, [.maskControl, .maskShift])
  }

  func testSingleModifierWarning() {
    XCTAssertTrue(ActivationModifiers.option.isSingleModifier)
    XCTAssertTrue(ActivationModifiers.control.isSingleModifier)
    XCTAssertFalse(ActivationModifiers.controlOption.isSingleModifier)
    XCTAssertTrue(ActivationModifiers.option.menuTitle.contains("déconseillé"))
  }

  func testRawValuesRoundTrip() {
    for option in ActivationModifiers.allCases {
      XCTAssertEqual(ActivationModifiers(rawValue: option.rawValue), option)
    }
  }
}

final class FormFieldTests: XCTestCase {
  let composer = FastPathComposer()

  func testEmptyRequiredField() {
    let target = PointerTarget(
      role: "AXTextField",
      title: "Adresse e-mail",
      isRequired: true,
      kind: .text
    )
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text,
      "Champ de texte « Adresse e-mail » : obligatoire, vide."
    )
  }

  func testFieldWithPlaceholder() {
    let target = PointerTarget(
      role: "AXTextField",
      title: "Recherche",
      placeholder: "Rechercher sur le web",
      kind: .text
    )
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text,
      "Champ de texte « Recherche » : vide, exemple « Rechercher sur le web »."
    )
  }

  func testInvalidField() {
    let target = PointerTarget(
      role: "AXTextField",
      title: "Code postal",
      value: "75",
      isInvalid: true,
      kind: .text
    )
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text,
      "Champ de texte « Code postal » : en erreur, contient « 75 »."
    )
  }

  func testSecureField() {
    let target = PointerTarget(role: "AXSecureTextField", title: "Mot de passe", kind: .text)
    XCTAssertEqual(
      composer.compose(target, detail: .court)?.text,
      "Champ de texte sécurisé « Mot de passe » : vide."
    )
  }
}

final class FnTapDetectorTests: XCTestCase {
  func testCleanTap() {
    var detector = FnTapDetector()
    let start = Date()
    XCTAssertFalse(detector.update(fnDown: true, at: start, companionKeyDown: false))
    XCTAssertTrue(detector.update(fnDown: false, at: start.addingTimeInterval(0.15), companionKeyDown: false))
  }

  func testTapWithCompanionKeyIsIgnored() {
    var detector = FnTapDetector()
    let start = Date()
    _ = detector.update(fnDown: true, at: start, companionKeyDown: false)
    _ = detector.update(fnDown: true, at: start.addingTimeInterval(0.05), companionKeyDown: true)
    XCTAssertFalse(detector.update(fnDown: false, at: start.addingTimeInterval(0.2), companionKeyDown: false))
  }

  func testLongHoldIsIgnored() {
    var detector = FnTapDetector()
    let start = Date()
    _ = detector.update(fnDown: true, at: start, companionKeyDown: false)
    XCTAssertFalse(detector.update(fnDown: false, at: start.addingTimeInterval(1.5), companionKeyDown: false))
  }

  func testTooShortIsIgnored() {
    var detector = FnTapDetector()
    let start = Date()
    _ = detector.update(fnDown: true, at: start, companionKeyDown: false)
    XCTAssertFalse(detector.update(fnDown: false, at: start.addingTimeInterval(0.005), companionKeyDown: false))
  }

  func testReleaseWithoutPressDoesNothing() {
    var detector = FnTapDetector()
    XCTAssertFalse(detector.update(fnDown: false, at: Date(), companionKeyDown: false))
  }
}

final class TextCompletenessTests: XCTestCase {
  func testDetectsCutSentence() {
    XCTAssertTrue(TextCompleteness.looksTruncated("il est probable que"))
  }

  func testCompleteSentenceIsFine() {
    XCTAssertFalse(TextCompleteness.looksTruncated("Le bouton Enregistrer se trouve en haut."))
    XCTAssertFalse(TextCompleteness.looksTruncated("Vraiment ?"))
    XCTAssertFalse(TextCompleteness.looksTruncated("Fin…"))
  }

  func testShortLabelsAreIgnored() {
    XCTAssertFalse(TextCompleteness.looksTruncated("Enregistrer"))
    XCTAssertFalse(TextCompleteness.looksTruncated("OK"))
  }

  func testHeadingsAreNotProse() {
    XCTAssertFalse(TextCompleteness.looksTruncated("Réglages de sécurité"))
    XCTAssertFalse(TextCompleteness.looksTruncated("Contrôle de l'appareil"))
  }

  func testProseWithoutPunctuationIsTruncated() {
    XCTAssertTrue(TextCompleteness.looksTruncated("Le bouton Enregistrer se trouve en haut à droite"))
  }
}
