import AVFoundation
import AppKit
import ApplicationServices
import Foundation
import FoundationModels
import Translation
import VocalAICore

/// `VocalAI --diagnostic` prints what works on this Mac without needing the UI.
enum Diagnostics {
  static func run() async {
    print("=== VocalAI — diagnostic ===")
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")

    let accessibility = await MainActor.run { AXIsProcessTrusted() }
    let screen = await MainActor.run { CGPreflightScreenCaptureAccess() }
    print("Accessibilité : \(accessibility ? "accordée" : "absente")")
    print("Enregistrement de l'écran : \(screen ? "accordé" : "absent")")

    let voices = await MainActor.run { Speaker.installedFrenchVoices }
    let best = FrenchVoicePicker.best(in: voices)
    let activation = await MainActor.run { Settings.shared.activationModifiers.label }
    print("Touches d'activation : \(activation)")
    print(
      "Traduction anglais → français : \(await MainActor.run { Settings.shared.translateEnglish } ? "activée" : "désactivée")"
    )
    print("Voix françaises installées : \(voices.count)")
    print(
      "Meilleure voix : \(best.map { "\($0.name) (\($0.language), qualité \($0.quality))" } ?? "aucune")"
    )

    let modelAvailable = SystemLanguageModel.default.isAvailable
    print("Modèle local : \(modelAvailable ? "disponible" : "indisponible")")

    if screen {
      await captureAndRead()
    } else {
      print("OCR : ignoré (pas d'autorisation d'enregistrement de l'écran)")
    }

    if modelAvailable {
      await describeTestImage()
    } else {
      print("Modèle : ignoré (Apple Intelligence indisponible)")
    }

    print("=== fin du diagnostic ===")
  }

  private static func captureAndRead() async {
    let capturer = await MainActor.run { ScreenCapturer() }
    let recognizer = TextRecognizer()
    do {
      let rect = CGRect(x: 200, y: 200, width: 700, height: 300)
      let start = Date()
      let image = try await capturer.capture(rect: rect, displayID: nil)
      let captureTime = Date().timeIntervalSince(start)
      let lines = await recognizer.recognize(image: image, origin: rect.origin, scale: 2)
      print(
        String(
          format: "Capture : %d×%d px en %.0f ms, %d lignes de texte",
          image.width,
          image.height,
          captureTime * 1000,
          lines.count
        )
      )
      for line in lines.prefix(3) {
        print("  • \(line.text)")
      }
    } catch {
      print("Capture impossible : \(error.localizedDescription)")
    }
  }

  private static func describeTestImage() async {
    let image = await MainActor.run { makeTestImage() }
    let describer = await MainActor.run { VisualDescriber() }
    for pass in 1...2 {
      do {
        let start = Date()
        let text = try await describer.describe(
          image: image,
          hint: "bouton Enregistrer",
          detailed: false
        )
        let elapsed = Date().timeIntervalSince(start)
        print(String(format: "Réponse du modèle, passe %d (%.1f s) :", pass, elapsed))
        print("  \(text)")
        if SpeechShaper.looksEnglish(text) {
          print("  ⚠️ la réponse ne semble pas être en français")
        }
      } catch {
        print("Le modèle a échoué : \(error)")
        break
      }
    }
  }

  static func describeOnce() async {
    print("=== VocalAI — élément sous le curseur ===")
    let snapshot: (point: CGPoint, target: PointerTarget?) = await MainActor.run {
      let height = NSScreen.screens.first?.frame.maxY ?? 0
      let point = CursorRegion.accessibilityPoint(
        fromAppKit: NSEvent.mouseLocation,
        primaryHeight: height
      )
      let resolver = PointerResolver()
      return (point, resolver.resolve(at: point))
    }

    print(
      String(
        format: "Curseur (espace accessibilité) : %.0f, %.0f", snapshot.point.x, snapshot.point.y))
    guard let target = snapshot.target else {
      print("Aucun élément accessible à cet endroit.")
      return
    }

    print("Rôle : \(target.role) · type : \(target.kind.rawValue)")
    print("Nom : \(target.bestLabel ?? "—")")
    print("Application : \(target.appName ?? "—") · fenêtre : \(target.windowTitle ?? "—")")
    if let frame = target.frame {
      print("Cadre : x=\(Int(frame.x)) y=\(Int(frame.y)) \(Int(frame.width))×\(Int(frame.height))")
    }

    let composer = FastPathComposer()
    if let brief = composer.compose(target, detail: .court) {
      print("Phrase courte : \(brief.text)")
    } else {
      print("Phrase courte : (chemin visuel nécessaire)")
    }
    if let detailed = composer.compose(target, detail: .detaille) {
      print("Phrase détaillée : \(detailed.text)")
    }

    let needsPixels = target.kind == .unknown || (target.kind == .text && target.textContent == nil)
    if needsPixels {
      await visualProbe(at: snapshot.point, target: target)
    }
  }

  private static func visualProbe(at point: CGPoint, target: PointerTarget) async {
    let height = await MainActor.run { NSScreen.screens.first?.frame.maxY ?? 0 }
    let screenRect = await MainActor.run { () -> CGRect in
      let screen = NSScreen.screens.first { screen in
        let appKitPoint = CursorRegion.appKitPoint(fromAccessibility: point, primaryHeight: height)
        return screen.frame.contains(appKitPoint)
      }
      let frame = screen?.frame ?? .zero
      return CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
    }

    let rect: CGRect
    if let elementRect = target.frame?.cgRect, elementRect.width * elementRect.height <= 700_000 {
      rect = CursorRegion.padded(elementRect, by: 10, in: screenRect)
    } else {
      rect = CursorRegion.region(
        around: point, size: CGSize(width: 640, height: 420), in: screenRect)
    }

    let capturer = await MainActor.run { ScreenCapturer() }
    let recognizer = TextRecognizer()
    do {
      let start = Date()
      let image = try await capturer.capture(rect: rect, displayID: nil)
      print(
        String(
          format: "Zone capturée : %d×%d px en %.0f ms", image.width, image.height,
          Date().timeIntervalSince(start) * 1000))

      let lines = await recognizer.recognize(image: image, origin: rect.origin, scale: 2)
      print("OCR : \(lines.count) lignes")
      if let paragraph = ParagraphExtractor.nearestParagraph(
        lines: lines, cursor: point, maxChars: 240)
      {
        print("Lecture OCR : \(paragraph)")
        return
      }

      guard SystemLanguageModel.default.isAvailable else { return }
      let describer = await MainActor.run { VisualDescriber() }
      let prepared = await MainActor.run { ImagePreparer.downscale(image) }
      let modelStart = Date()
      let text = try await describer.describe(
        image: prepared, hint: target.bestLabel ?? "", detailed: false)
      print(String(format: "Modèle (%.1f s) : %@", Date().timeIntervalSince(modelStart), text))
    } catch {
      print("Sonde visuelle impossible : \(error.localizedDescription)")
    }
  }

  static func simulateInspect(seconds: Double) async {
    print("=== VocalAI — simulation d'écoute (\(Int(seconds)) s) ===")
    if await MainActor.run(body: { Settings.shared.voiceEngine == .kokoro }) {
      do {
        try await KokoroService.shared.startIfNeeded()
        print("Kokoro : prêt")
      } catch {
        print("Kokoro indisponible, voix Apple : \(error.localizedDescription)")
      }
    }
    let coordinator = await MainActor.run { DescriptionCoordinator() }
    await MainActor.run {
      coordinator.onStateChange = { state in print("État : \(state)") }
      coordinator.onSpoken = { text in print("Voix : \(text)") }
      coordinator.begin()
    }

    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
      await MainActor.run { coordinator.tick(escapePressed: false) }
      try? await Task.sleep(nanoseconds: 100_000_000)
    }

    await MainActor.run { coordinator.end() }
    await MainActor.run { KokoroService.shared.shutdown() }
    print("=== fin de la simulation ===")
  }

  static func kokoroInstall() async {
    print("=== VocalAI — installation de Kokoro ===")
    do {
      try await KokoroInstaller.install { line in
        print("  \(line)")
      }
      print("Installation terminée : \(KokoroPaths.root.path)")
    } catch {
      print("Échec : \(error.localizedDescription)")
    }
  }

  static func kokoroTest() async {
    print("=== VocalAI — test Kokoro ===")
    let service = await MainActor.run { KokoroService.shared }
    do {
      let start = Date()
      try await service.startIfNeeded()
      print(String(format: "moteur prêt en %.1f s", Date().timeIntervalSince(start)))

      for pass in 1...3 {
        let began = Date()
        let data = try await service.synthesize(
          "Le bouton Enregistrer se trouve en haut à droite.",
          speed: 1.0
        )
        print(
          String(
            format: "synthèse %d : %.0f ms — %d octets", pass,
            Date().timeIntervalSince(began) * 1000, data.count))
        if pass == 1 {
          let path = KokoroPaths.root.appendingPathComponent("test.wav")
          try data.write(to: path)
          print("fichier : \(path.path)")
        }
      }

      let data = try await service.synthesize("Voici la voix Kokoro.", speed: 1.0)
      let player = try AVAudioPlayer(data: data)
      player.play()
      print("lecture…")
      try await Task.sleep(nanoseconds: 3_000_000_000)
      await MainActor.run { KokoroService.shared.shutdown() }
      print("=== fin du test ===")
    } catch {
      print("Échec : \(error.localizedDescription)")
    }
  }

  static func translateTest(_ text: String) async {
    print("=== VocalAI — test de traduction ===")
    print("Texte : \(text)")
    print("Détecté comme anglais : \(LanguageDetector.isEnglish(text) ? "oui" : "non")")

    let source = Locale.Language(identifier: "en")
    let target = Locale.Language(identifier: "fr")
    let status = await LanguageAvailability().status(from: source, to: target)
    switch status {
    case .installed: print("Paire en→fr : installée")
    case .supported: print("Paire en→fr : prise en charge, mais pas installée")
    default: print("Paire en→fr : non prise en charge")
    }

    let service = await MainActor.run { TranslationService.shared }
    let samples = [
      text,
      "Open the settings panel and choose the audio tab.",
    ]
    for (index, sample) in samples.enumerated() {
      let start = Date()
      let french = await service.french(for: sample)
      print(
        String(
          format: "Traduction %d en %.0f ms :", index + 1, Date().timeIntervalSince(start) * 1000))
      print("  \(french ?? "échec (aucun moteur disponible)")")
    }
  }

  static func speakText(_ text: String) async {
    print("=== VocalAI — test de parole ===")
    print("Entrée : \(text)")
    let engine = await MainActor.run { Settings.shared.voiceEngine }
    if engine == .kokoro {
      do { try await KokoroService.shared.startIfNeeded() } catch {
        print("Kokoro indisponible : \(error.localizedDescription)")
      }
    }
    let coordinator = await MainActor.run { DescriptionCoordinator() }
    await MainActor.run {
      coordinator.onSpoken = { spoken in print("Voix : \(spoken)") }
      coordinator.preview(text)
    }
    try? await Task.sleep(nanoseconds: 5_000_000_000)
    await MainActor.run { coordinator.shutdown() }
  }

  static func whereAmITest() async {
    print("=== VocalAI — où suis-je ? ===")
    let coordinator = await MainActor.run { DescriptionCoordinator() }
    await MainActor.run {
      coordinator.onSpoken = { spoken in print("Voix : \(spoken)") }
      coordinator.whereAmI()
    }
    try? await Task.sleep(nanoseconds: 4_000_000_000)
    await MainActor.run { coordinator.shutdown() }
  }

  static func fnWatchTest() async {
    print("=== touche d'annonce : appuie sur fn ET sur ⌥ droit (12 s) ===")
    let watcher = await MainActor.run { AnnounceKeyWatcher() }
    await MainActor.run {
      watcher.onFlagsChanged = { flags, keyCode in
        print(
          "événement · keyCode=\(keyCode) · fn=\(flags.contains(.maskSecondaryFn)) · alt=\(flags.contains(.maskAlternate))"
        )
      }
      watcher.onTap = { print("→ tape détectée") }
      watcher.start()
      print("capture : \(watcher.isUsingEventTap ? "event tap" : "sondage des drapeaux")")
    }
    try? await Task.sleep(nanoseconds: 12_000_000_000)
    await MainActor.run { watcher.stop() }
    print("=== fin ===")
  }

  static func announceKeyTest() async {
    print("=== simulation d'une tape ⌥ droit ===")
    let watcher = await MainActor.run { AnnounceKeyWatcher() }
    var fired = false
    await MainActor.run {
      watcher.onFlagsChanged = { flags, keyCode in
        print("événement key=\(keyCode) alt=\(flags.contains(.maskAlternate))")
      }
      watcher.onTap = {
        fired = true
        print("→ tape détectée")
      }
      watcher.setMode(.rightOption)
      watcher.start()
      print("capture : \(watcher.isUsingEventTap ? "event tap" : "sondage")")
    }

    try? await Task.sleep(nanoseconds: 400_000_000)
    postRightOption(down: true)
    try? await Task.sleep(nanoseconds: 120_000_000)
    postRightOption(down: false)
    try? await Task.sleep(nanoseconds: 1_200_000_000)

    await MainActor.run { watcher.stop() }
    print(fired ? "résultat : OK" : "résultat : non détecté")
  }

  private static func postRightOption(down: Bool) {
    guard let event = CGEvent(source: nil) else { return }
    event.type = .flagsChanged
    event.flags = down ? [.maskAlternate] : []
    event.setIntegerValueField(.keyboardEventKeycode, value: 61)
    event.post(tap: .cgSessionEventTap)
  }

  static func ocrParagraphTest() async {
    print("=== OCR : reconstruction d'un paragraphe ===")
    let lines = [
      "Notez que si votre Mac énonce des éléments sans que vous n'ayez rien configuré, il",
      "est probable que VoiceOver soit activé par inadvertance. Pour le désactiver",
      "rapidement, maintenez la commande enfoncée tout en appuyant trois fois sur la",
      "touche Touch ID (si disponible).",
    ]
    let image = await MainActor.run { renderParagraph(lines) }
    let recognizer = TextRecognizer()
    let recognized = await recognizer.recognize(
      image: image,
      origin: .zero,
      scale: 2
    )
    print("lignes reconnues : \(recognized.count)")
    let paragraph = ParagraphExtractor.nearestParagraph(
      lines: recognized,
      cursor: CGPoint(x: 400, y: 60),
      maxChars: 600
    )
    print("paragraphe :")
    print(paragraph ?? "(aucun)")
  }

  @MainActor
  private static func renderParagraph(_ lines: [String]) -> CGImage {
    let width = 1800
    let height = 600
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: CGFloat(width), height: CGFloat(height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)).fill()
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 30, weight: .regular),
      .foregroundColor: NSColor.black,
    ]
    for (index, line) in lines.enumerated() {
      let y = CGFloat(height) - 90 - CGFloat(index) * 70
      (line as NSString).draw(at: NSPoint(x: 40, y: y), withAttributes: attributes)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
  }

  @MainActor
  private static func makeTestImage() -> CGImage {
    let size = NSSize(width: 640, height: 240)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 44, weight: .semibold),
      .foregroundColor: NSColor.black,
    ]
    ("Enregistrer" as NSString).draw(at: NSPoint(x: 40, y: 140), withAttributes: attributes)
    let small: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 24),
      .foregroundColor: NSColor.darkGray,
    ]
    ("Annuler la modification en cours" as NSString).draw(
      at: NSPoint(x: 40, y: 60), withAttributes: small)
    image.unlockFocus()

    if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      return cgImage
    }
    let context = CGContext(
      data: nil,
      width: Int(size.width),
      height: Int(size.height),
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    return context.makeImage()!
  }
}
