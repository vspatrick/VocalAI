import AppKit
import CoreGraphics
import VocalAICore

/// Ties everything together: pointer → target → French sentence → voice.
@MainActor
final class DescriptionCoordinator {
  enum State: Equatable {
    case idle
    case listening
    case thinking
    case speaking
  }

  private let resolver = PointerResolver()
  private let capturer = ScreenCapturer()
  private let recognizer = TextRecognizer()
  private let visual = VisualDescriber()
  private let composer = FastPathComposer()
  private let speaker = Speaker()
  private let ring = CursorRingWindow()
  private let settings = Settings.shared
  private let permissions = PermissionCenter.shared

  private var dedup = TargetDeduplicator()
  private var visualTask: Task<Void, Never>?
  private var translationTask: Task<Void, Never>?
  private var continuation: String?
  private var lastSpoken: String?
  private var currentTarget: PointerTarget?
  private var currentAXPoint: CGPoint = .zero
  private var primaryHeight: CGFloat = 0
  private var lastResolveAt = Date.distantPast
  private var isInspecting = false
  private var didWarnPermissions = false
  private var oneShotActive = false

  private(set) var state: State = .idle {
    didSet { onStateChange?(state) }
  }

  var onStateChange: ((State) -> Void)?
  var onSpoken: ((String) -> Void)?

  init() {
    speaker.onSpeakingChanged = { [weak self] speaking in
      guard let self else { return }
      guard !speaking else { return }
      if self.isInspecting {
        self.setState(.listening)
        self.ring.setState(.listening)
      } else {
        self.setState(.idle)
        self.ring.hide()
      }
      self.oneShotActive = false
    }
  }

  // MARK: - Session lifecycle

  func begin() {
    guard !isInspecting else { return }
    isInspecting = true
    dedup.reset()
    continuation = nil
    setState(.listening)
    Earcons.shared.play(.listening)
    warnAboutPermissionsIfNeeded()
  }

  func end() {
    guard isInspecting else { return }
    isInspecting = false
    visualTask?.cancel()
    visualTask = nil
    translationTask?.cancel()
    translationTask = nil
    speaker.stop()
    continuation = nil
    ring.hide()
    setState(.idle)
    Earcons.shared.play(.stopped)
  }

  func shutdown() {
    visualTask?.cancel()
    speaker.stop()
    ring.hide()
  }

  // MARK: - Polling

  func tick(escapePressed: Bool) {
    guard isInspecting else { return }

    if escapePressed {
      oneShotActive = false
      speaker.stop()
      Earcons.shared.play(.stopped)
      visualTask?.cancel()
      visualTask = nil
      translationTask?.cancel()
      translationTask = nil
      setState(.listening)
      ring.setState(.listening)
      return
    }

    // A one-shot description keeps the floor until it has finished speaking,
    // otherwise pointing would talk over it.
    guard !oneShotActive else { return }

    let now = Date()
    guard now.timeIntervalSince(lastResolveAt) >= 0.08 else { return }
    lastResolveAt = now

    guard let primary = NSScreen.screens.first else { return }
    primaryHeight = primary.frame.maxY
    currentAXPoint = CursorRegion.accessibilityPoint(
      fromAppKit: NSEvent.mouseLocation,
      primaryHeight: primary.frame.maxY
    )

    guard let target = resolver.resolve(at: currentAXPoint) else {
      ring.hide()
      return
    }

    currentTarget = target
    updateRing(for: target)

    let key = TargetDeduplicator.Key(target)
    guard dedup.shouldDescribe(key) else { return }
    handle(target)
  }

  func reloadVoice() {
    speaker.reloadVoice()
  }

  /// Says a short sentence without touching inspect state.
  func preview(_ text: String) {
    speak(text, continuation: nil)
  }

  // MARK: - Actions

  /// « Où suis-je ? » : application, élément focalisé, fenêtre, état.
  func whereAmI() {
    let front = NSWorkspace.shared.frontmostApplication?.localizedName
    guard let target = resolver.focusedTarget() else {
      speak("\(front ?? "Application"). Aucun élément n'a le focus.", continuation: nil)
      return
    }

    var parts: [String] = []
    if let name = target.appName ?? front {
      parts.append("\(name).")
    }
    if let composed = composer.compose(target, detail: .detaille), !composed.text.isEmpty {
      parts.append(composed.text)
    }
    if let window = target.windowTitle, !window.isEmpty,
      window.localizedCaseInsensitiveCompare(target.appName ?? front ?? "") != .orderedSame
    {
      parts.append("Fenêtre « \(window) ».")
    }
    speak(parts.joined(separator: " "), continuation: nil)
  }

  func togglePause() {
    speaker.togglePause()
  }

  func nextParagraph() {
    guard let continuation, !continuation.isEmpty else {
      speak("Pas de suite.", continuation: nil)
      return
    }
    let (head, tail) = TextChunker.split(continuation, maxChars: 240)
    speak(head, continuation: tail)
  }

  /// A window or dialog just appeared.
  func announceChange(_ target: PointerTarget) {
    guard settings.announceChanges else { return }
    if let composed = composer.compose(target, detail: .detaille) {
      speak(composed.text, continuation: nil)
    }
  }

  func repeatLast() {
    oneShotActive = true
    guard let lastSpoken, !lastSpoken.isEmpty else {
      speak(FrenchStrings.nothingHere, continuation: nil)
      return
    }
    speak(lastSpoken, continuation: nil)
  }

  func moreDetails() {
    if let continuation, !continuation.isEmpty {
      let (head, tail) = TextChunker.split(continuation, maxChars: 240)
      speak(head, continuation: tail)
      return
    }
    guard let target = currentTarget else { return }
    if let detailed = composer.compose(target, detail: .detaille), detailed.text != lastSpoken {
      speak(detailed.text, continuation: detailed.continuation)
      return
    }
    runVisual(target)
  }

  func describeWindow() {
    oneShotActive = true
    guard let primary = NSScreen.screens.first else { return }
    primaryHeight = primary.frame.maxY
    currentAXPoint = CursorRegion.accessibilityPoint(
      fromAppKit: NSEvent.mouseLocation,
      primaryHeight: primary.frame.maxY
    )

    guard let window = resolver.resolveWindow(at: currentAXPoint) else {
      speak(FrenchStrings.nothingHere, continuation: nil)
      return
    }
    currentTarget = window
    updateRing(for: window)

    if let result = composer.compose(window, detail: .detaille) {
      speak(result.text, continuation: result.continuation)
    } else {
      runVisual(window)
    }
  }

  // MARK: - Fast path

  private func handle(_ target: PointerTarget) {
    guard let result = composer.compose(target, detail: settings.detail) else {
      runVisual(target)
      return
    }

    // A paragraph split by inline formatting often ends mid-sentence in the
    // accessibility tree. Re-read the visible area so the whole sentence is said.
    let textRoles: Set<String> = ["StaticText", "Heading"]
    if target.kind == .text,
      textRoles.contains(TargetClassifier.normalize(target.role)),
      TextCompleteness.looksTruncated(result.text),
      CGPreflightScreenCaptureAccess()
    {
      readVisibleParagraph(fallback: result)
      return
    }

    if result.preferVisual, settings.visualEnabled, visual.availability() == .ready {
      runVisual(target, fallback: result)
      return
    }
    speak(result.text, continuation: result.continuation)
  }

  /// OCR of the paragraph around the cursor, used when AX text is fragmented.
  private func readVisibleParagraph(fallback: FastPathComposer.Result) {
    visualTask?.cancel()
    let point = currentAXPoint
    let screenRect = axFrameOfScreen(at: point)
    let displayID = displayID(at: point)
    let scale = scale(at: point)
    let rect = CursorRegion.region(
      around: point,
      size: CGSize(width: 760, height: 440),
      in: screenRect
    )

    setState(.thinking)
    ring.setState(.thinking)
    if speaker.isSpeaking { speaker.stop() }

    visualTask = Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let image = try await self.capturer.capture(rect: rect, displayID: displayID)
        let lines = await self.recognizer.recognize(
          image: image,
          origin: rect.origin,
          scale: scale
        )
        if Task.isCancelled { return }
        let paragraph = ParagraphExtractor.nearestParagraph(
          lines: lines,
          cursor: point,
          maxChars: 600
        )
        if let paragraph, paragraph.count > fallback.text.count {
          self.speak(paragraph, continuation: nil)
        } else {
          self.speak(fallback.text, continuation: fallback.continuation)
        }
      } catch {
        if Task.isCancelled { return }
        self.speak(fallback.text, continuation: fallback.continuation)
      }
    }
  }

  private func speak(_ raw: String, continuation: String?) {
    visualTask?.cancel()
    visualTask = nil
    translationTask?.cancel()
    translationTask = nil

    if settings.translateEnglish, LanguageDetector.isEnglish(raw) {
      translateThenSpeak(raw, continuation: continuation)
      return
    }
    speakNow(raw, continuation: continuation)
  }

  /// English sentence: translate first, then speak. The ring stays orange
  /// while the translation runs so the pause is explained.
  private func translateThenSpeak(_ text: String, continuation: String?) {
    setState(.thinking)
    ring.setState(.thinking)
    translationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      let french = await TranslationService.shared.french(for: text) ?? text
      if Task.isCancelled { return }
      self.speakNow(french, continuation: continuation)
    }
  }

  private func speakNow(_ raw: String, continuation: String?) {
    let shaped = SpeechShaper.shape(raw)
    guard !shaped.isEmpty else { return }

    lastSpoken = shaped
    onSpoken?(shaped)
    self.continuation = continuation
    setState(.speaking)
    ring.setState(.speaking)
    speaker.speak(shaped)
  }

  /// Keeps captures small: an element the size of a window is not a useful
  /// target, so fall back to the area around the cursor.
  private func visualRect(for target: PointerTarget, around point: CGPoint, in screenRect: CGRect)
    -> CGRect
  {
    let maxArea: CGFloat = 700_000
    if let frame = target.frame?.cgRect,
      frame.width * frame.height <= maxArea,
      frame.width > 8,
      frame.height > 8
    {
      return CursorRegion.padded(frame, by: 10, in: screenRect)
    }
    return CursorRegion.region(around: point, size: CGSize(width: 640, height: 420), in: screenRect)
  }

  private func beginStreamedSpeech() {
    speaker.stop()
    setState(.speaking)
    ring.setState(.speaking)
  }

  // MARK: - Visual path

  private func runVisual(_ target: PointerTarget, fallback: FastPathComposer.Result? = nil) {
    visualTask?.cancel()

    guard settings.visualEnabled, visual.availability() == .ready else {
      if let fallback {
        speak(fallback.text, continuation: fallback.continuation)
      } else if let text = target.textContent {
        speak(text, continuation: nil)
      } else {
        speak(FrenchStrings.nothingHere, continuation: nil)
      }
      return
    }

    let point = currentAXPoint
    let screenRect = axFrameOfScreen(at: point)
    let displayID = displayID(at: point)
    let scale = scale(at: point)
    let rect = visualRect(for: target, around: point, in: screenRect)

    setState(.thinking)
    ring.setState(.thinking)
    if speaker.isSpeaking { speaker.stop() }

    visualTask = Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let image = try await self.capturer.capture(rect: rect, displayID: displayID)
        if Task.isCancelled { return }

        if target.kind == .text || target.kind == .unknown {
          let lines = await self.recognizer.recognize(
            image: image,
            origin: rect.origin,
            scale: scale
          )
          if Task.isCancelled { return }
          if let paragraph = ParagraphExtractor.nearestParagraph(
            lines: lines,
            cursor: point,
            maxChars: 240
          ) {
            self.speak(paragraph, continuation: nil)
            return
          }
        }

        let prepared = ImagePreparer.downscale(image)
        var emitted = false
        var text = try await self.visual.describe(
          image: prepared,
          hint: target.bestLabel ?? "",
          detailed: self.settings.detail == .detaille
        ) { sentence in
          let shaped = SpeechShaper.shape(sentence)
          guard !shaped.isEmpty else { return }
          if !emitted {
            emitted = true
            self.beginStreamedSpeech()
          }
          self.speaker.enqueue(shaped)
        }
        if Task.isCancelled { return }

        if SpeechShaper.looksEnglish(text), !emitted {
          text = try await self.visual.describe(
            image: prepared,
            hint: target.bestLabel ?? "",
            detailed: self.settings.detail == .detaille,
            forceFrench: true
          )
        }
        if Task.isCancelled { return }

        if emitted {
          return
        }

        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          self.speak(fallback?.text ?? FrenchStrings.nothingHere, continuation: nil)
        } else {
          self.speak(text, continuation: nil)
        }
      } catch {
        if Task.isCancelled { return }
        if let fallback {
          self.speak(fallback.text, continuation: fallback.continuation)
        } else if let text = target.textContent {
          self.speak(text, continuation: nil)
        } else {
          self.speak(FrenchStrings.nothingHere, continuation: nil)
        }
      }
    }
  }

  // MARK: - Geometry

  private func updateRing(for target: PointerTarget) {
    guard settings.ringEnabled else { return }
    guard let primary = NSScreen.screens.first else { return }

    let axRect: CGRect
    if let frame = target.frame, !frame.isEmpty {
      axRect = frame.cgRect
    } else {
      let screenRect = axFrameOfScreen(at: currentAXPoint)
      axRect = CursorRegion.region(
        around: currentAXPoint,
        size: CGSize(width: 480, height: 320),
        in: screenRect
      )
    }

    let appKitRect = CursorRegion.appKitRect(
      fromAccessibility: axRect,
      primaryHeight: primary.frame.maxY
    )
    ring.show(
      appKitRect: appKitRect,
      label: RoleVocabulary.capitalizedFrench(for: target.role, subrole: target.subrole),
      state: ringState,
      autoHideAfter: isInspecting ? nil : 2.4
    )
  }

  private var ringState: RingState {
    switch state {
    case .idle, .listening: return .listening
    case .thinking: return .thinking
    case .speaking: return .speaking
    }
  }

  private func screen(at axPoint: CGPoint) -> NSScreen? {
    let primary = NSScreen.screens.first
    let height = primary?.frame.maxY ?? 0
    let appKitPoint = CursorRegion.appKitPoint(
      fromAccessibility: axPoint,
      primaryHeight: height
    )
    return NSScreen.screens.first { $0.frame.contains(appKitPoint) }
  }

  private func displayID(at axPoint: CGPoint) -> CGDirectDisplayID? {
    guard let screen = screen(at: axPoint) else { return nil }
    return (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
      .uint32Value
  }

  private func scale(at axPoint: CGPoint) -> Double {
    Double(screen(at: axPoint)?.backingScaleFactor ?? 2)
  }

  private func axFrameOfScreen(at axPoint: CGPoint) -> CGRect {
    guard let primary = NSScreen.screens.first else { return .zero }
    guard let screen = screen(at: axPoint) else {
      return CGRect(x: 0, y: 0, width: primary.frame.width, height: primary.frame.height)
    }
    let height = primary.frame.maxY
    return CGRect(
      x: screen.frame.minX,
      y: height - screen.frame.maxY,
      width: screen.frame.width,
      height: screen.frame.height
    )
  }

  // MARK: - Helpers

  private func setState(_ newState: State) {
    guard state != newState else { return }
    state = newState
  }

  private func warnAboutPermissionsIfNeeded() {
    guard !didWarnPermissions else { return }
    didWarnPermissions = true
    if !permissions.accessibilityGranted {
      oneShotActive = true
      speak(FrenchStrings.permissionMissingAccessibility, continuation: nil)
    } else if !permissions.screenRecordingGranted {
      oneShotActive = true
      speak(FrenchStrings.permissionMissingScreen, continuation: nil)
    }
  }
}
