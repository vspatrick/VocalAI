import AppKit
import Carbon.HIToolbox
import VocalAICore
import os

@main
struct VocalAIApp {
  static var delegate: AppDelegate?

  static func main() {
    if CommandLine.arguments.contains("--diagnostic") {
      runHeadless { await Diagnostics.run() }
    }
    if CommandLine.arguments.contains("--describe-once") {
      runHeadless { await Diagnostics.describeOnce() }
    }
    if let index = CommandLine.arguments.firstIndex(of: "--inspect") {
      let next = index + 1
      let seconds =
        next < CommandLine.arguments.count
        ? Double(CommandLine.arguments[next]) ?? 4
        : 4
      runHeadless { await Diagnostics.simulateInspect(seconds: seconds) }
    }
    if CommandLine.arguments.contains("--kokoro-install") {
      runHeadless { await Diagnostics.kokoroInstall() }
    }
    if CommandLine.arguments.contains("--kokoro-test") {
      runHeadless { await Diagnostics.kokoroTest() }
    }
    if CommandLine.arguments.contains("--fn-watch") {
      runHeadless { await Diagnostics.fnWatchTest() }
    }
    if CommandLine.arguments.contains("--announce-test") {
      runHeadless { await Diagnostics.announceKeyTest() }
    }
    if CommandLine.arguments.contains("--ocr-test") {
      runHeadless { await Diagnostics.ocrParagraphTest() }
    }
    if CommandLine.arguments.contains("--whereami") {
      runHeadless { await Diagnostics.whereAmITest() }
    }
    if let index = CommandLine.arguments.firstIndex(of: "--speak") {
      let next = index + 1
      let text =
        next < CommandLine.arguments.count
        ? CommandLine.arguments[next]
        : "The document has been saved to your desktop."
      runHeadless { await Diagnostics.speakText(text) }
    }
    if let index = CommandLine.arguments.firstIndex(of: "--translate") {
      let next = index + 1
      let text =
        next < CommandLine.arguments.count
        ? CommandLine.arguments[next]
        : "The quick brown fox jumps over the lazy dog and keeps running through the field."
      runHeadless { await Diagnostics.translateTest(text) }
    }

    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    delegate = appDelegate
    application.delegate = appDelegate
    application.setActivationPolicy(.accessory)
    application.run()
  }

  /// Runs an async headless command while keeping the main actor serviced
  /// (the main thread cannot block on a semaphore: MainActor work needs it).
  private static func runHeadless(_ operation: @escaping @Sendable () async -> Void) -> Never {
    setvbuf(stdout, nil, _IONBF, 0)
    let finished = OSAllocatedUnfairLock(initialState: false)
    Task.detached {
      await operation()
      finished.withLock { $0 = true }
    }
    while !finished.withLock({ $0 }) {
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    exit(0)
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private let watcher = ModifierWatcher()
  private let coordinator = DescriptionCoordinator()
  private let permissions = PermissionCenter.shared
  private let settings = Settings.shared
  private let changeWatcher = AXChangeWatcher()
  private let announceKeyWatcher = AnnounceKeyWatcher()
  private var installProgress: String?
  private var lastMenuRebuild = Date.distantPast

  private enum Hotkey {
    static let describeWindow: UInt32 = 1
    static let repeatLast: UInt32 = 2
    static let whereAmI: UInt32 = 3
    static let pauseResume: UInt32 = 4
    static let nextParagraph: UInt32 = 5
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    setupStatusItem()
    setupHotkeys()
    setupWatcher()

    coordinator.onStateChange = { [weak self] state in
      self?.updateStatusIcon(for: state)
    }

    KokoroService.shared.onStatusChange = { [weak self] _ in
      self?.rebuildMenu()
    }

    if KokoroPaths.isInstalled {
      KokoroPaths.killStaleServers()
    }

    if settings.voiceEngine == .kokoro, KokoroPaths.isInstalled {
      Task { try? await KokoroService.shared.startIfNeeded() }
    }

    changeWatcher.onTarget = { [weak self] target in
      self?.coordinator.announceChange(target)
    }
    changeWatcher.setEnabled(settings.announceChanges)
    changeWatcher.start()

    announceActivation()

    if settings.translateEnglish {
      DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
        Task { await TranslationService.shared.prewarm() }
      }
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
      self?.showOnboardingIfNeeded()
    }
  }

  /// Says « VocalAI activée » once the chosen voice can actually speak.
  private func announceActivation() {
    let phrase = "VocalAI activée."

    guard settings.voiceEngine == .kokoro, KokoroPaths.isInstalled else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
        self?.coordinator.preview(phrase)
      }
      return
    }

    // Kokoro takes a couple of seconds to load its model; wait for it so the
    // announcement is in the chosen voice rather than the fallback one.
    Task {
      let deadline = Date().addingTimeInterval(8)
      while !KokoroService.shared.isReady, Date() < deadline {
        try? await Task.sleep(nanoseconds: 150_000_000)
      }
      coordinator.preview(phrase)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    watcher.stop()
    announceKeyWatcher.stop()
    changeWatcher.stop()
    coordinator.shutdown()
    KokoroService.shared.shutdown()
  }

  // MARK: - Setup

  private func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      button.image = StatusGlyph.reticle()
      button.toolTip = FrenchStrings.menuHint
    }

    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    statusItem = item
    rebuildMenu()
  }

  private func setupWatcher() {
    watcher.onBecomeActive = { [weak self] in self?.coordinator.begin() }
    watcher.onBecomeInactive = { [weak self] in self?.coordinator.end() }
    watcher.onTick = { [weak self] escapePressed in
      self?.coordinator.tick(escapePressed: escapePressed)
    }
    watcher.setModifiers(settings.activationModifiers.eventFlags)
    watcher.start()
  }

  private func setupHotkeys() {
    let modifiers = controlKey | optionKey
    HotkeyManager.shared.register(
      keyCode: kVK_ANSI_D,
      carbonModifiers: modifiers,
      id: Hotkey.describeWindow
    ) { [weak self] in
      self?.coordinator.describeWindow()
    }
    HotkeyManager.shared.register(
      keyCode: kVK_ANSI_S,
      carbonModifiers: modifiers,
      id: Hotkey.repeatLast
    ) { [weak self] in
      self?.coordinator.repeatLast()
    }
    HotkeyManager.shared.register(
      keyCode: kVK_ANSI_P,
      carbonModifiers: modifiers,
      id: Hotkey.pauseResume
    ) { [weak self] in
      self?.coordinator.togglePause()
    }
    HotkeyManager.shared.register(
      keyCode: kVK_ANSI_N,
      carbonModifiers: modifiers,
      id: Hotkey.nextParagraph
    ) { [weak self] in
      self?.coordinator.nextParagraph()
    }

    // Une tape sur la touche choisie remplace ⌃⌥W.
    announceKeyWatcher.setMode(settings.announcementKey)
    announceKeyWatcher.onTap = { [weak self] in self?.coordinator.whereAmI() }
    announceKeyWatcher.start()
  }

  // MARK: - Menu

  func menuWillOpen(_ menu: NSMenu) {
    rebuildMenu()
  }

  private func rebuildMenu() {
    guard let menu = statusItem?.menu else { return }
    menu.removeAllItems()

    let hint = NSMenuItem(
      title: "Maintenir \(settings.activationModifiers.label) et pointer pour écouter",
      action: nil,
      keyEquivalent: ""
    )
    hint.isEnabled = false
    menu.addItem(hint)
    menu.addItem(activationMenu())
    menu.addItem(.separator())

    let describe = NSMenuItem(
      title: FrenchStrings.menuDescribeWindow,
      action: #selector(describeWindowAction),
      keyEquivalent: ""
    )
    describe.target = self
    menu.addItem(describe)

    let repeatItem = NSMenuItem(
      title: FrenchStrings.menuRepeat,
      action: #selector(repeatAction),
      keyEquivalent: ""
    )
    repeatItem.target = self
    menu.addItem(repeatItem)

    let details = NSMenuItem(
      title: "Plus de détails",
      action: #selector(detailsAction),
      keyEquivalent: ""
    )
    details.target = self
    menu.addItem(details)

    let whereAmI = NSMenuItem(
      title: "Où suis-je ?  \(settings.announcementKey.label)",
      action: #selector(whereAmIAction),
      keyEquivalent: ""
    )
    whereAmI.target = self
    menu.addItem(whereAmI)
    menu.addItem(announceKeyMenu())

    let pause = NSMenuItem(
      title: "Pause / reprendre  ⌃⌥P",
      action: #selector(pauseAction),
      keyEquivalent: ""
    )
    pause.target = self
    menu.addItem(pause)

    let next = NSMenuItem(
      title: "Suite du texte  ⌃⌥N",
      action: #selector(nextAction),
      keyEquivalent: ""
    )
    next.target = self
    menu.addItem(next)
    menu.addItem(.separator())

    if !KokoroPaths.isInstalled {
      let installTitle: String
      if let installProgress {
        installTitle = "Installation de Kokoro… \(installProgress)"
      } else {
        installTitle = "Installer la voix Kokoro… (~400 Mo)"
      }
      let installKokoro = NSMenuItem(
        title: installTitle,
        action: #selector(installKokoroAction),
        keyEquivalent: ""
      )
      installKokoro.target = self
      installKokoro.isEnabled = installProgress == nil
      menu.addItem(installKokoro)
      menu.addItem(.separator())
    }

    let detailedMode = NSMenuItem(
      title: FrenchStrings.menuDetails,
      action: #selector(toggleDetailAction),
      keyEquivalent: ""
    )
    detailedMode.target = self
    detailedMode.state = settings.detail == .detaille ? .on : .off
    menu.addItem(detailedMode)

    let ringItem = NSMenuItem(
      title: "Afficher l'anneau sous le curseur",
      action: #selector(toggleRingAction),
      keyEquivalent: ""
    )
    ringItem.target = self
    ringItem.state = settings.ringEnabled ? .on : .off
    menu.addItem(ringItem)

    let visualItem = NSMenuItem(
      title: "Décrire les images avec le modèle local",
      action: #selector(toggleVisualAction),
      keyEquivalent: ""
    )
    visualItem.target = self
    visualItem.state = settings.visualEnabled ? .on : .off
    menu.addItem(visualItem)

    let translateItem = NSMenuItem(
      title: "Traduire l'anglais en français",
      action: #selector(toggleTranslateAction),
      keyEquivalent: ""
    )
    translateItem.target = self
    translateItem.state = settings.translateEnglish ? .on : .off
    menu.addItem(translateItem)

    let announceItem = NSMenuItem(
      title: "Annoncer les fenêtres et dialogues",
      action: #selector(toggleAnnounceAction),
      keyEquivalent: ""
    )
    announceItem.target = self
    announceItem.state = settings.announceChanges ? .on : .off
    menu.addItem(announceItem)

    let earconsItem = NSMenuItem(
      title: "Sons d'état",
      action: #selector(toggleEarconsAction),
      keyEquivalent: ""
    )
    earconsItem.target = self
    earconsItem.state = settings.earcons ? .on : .off
    menu.addItem(earconsItem)

    menu.addItem(.separator())
    menu.addItem(voiceMenu())
    menu.addItem(permissionsMenu())
    menu.addItem(statusMenuItem())
    menu.addItem(.separator())

    let quit = NSMenuItem(
      title: FrenchStrings.menuQuit,
      action: #selector(quitAction),
      keyEquivalent: "q"
    )
    quit.target = self
    menu.addItem(quit)
  }

  private func voiceMenu() -> NSMenuItem {
    let parent = NSMenuItem(title: FrenchStrings.menuVoice, action: nil, keyEquivalent: "")
    let submenu = NSMenu()

    let apple = NSMenuItem(
      title: "Apple — \(Speaker.appleVoiceName)",
      action: #selector(selectEngineAction(_:)),
      keyEquivalent: ""
    )
    apple.target = self
    apple.representedObject = VoiceEngine.apple.rawValue
    apple.state = settings.voiceEngine == .apple ? .on : .off
    submenu.addItem(apple)

    if KokoroPaths.isInstalled {
      let kokoro = NSMenuItem(
        title: "Kokoro — neuronale (ff_siwis)",
        action: #selector(selectEngineAction(_:)),
        keyEquivalent: ""
      )
      kokoro.target = self
      kokoro.representedObject = VoiceEngine.kokoro.rawValue
      kokoro.state = settings.voiceEngine == .kokoro ? .on : .off
      submenu.addItem(kokoro)

      if let status = kokoroStatusTitle() {
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        submenu.addItem(statusItem)
      }

      let reinstall = NSMenuItem(
        title: "Réinstaller la voix Kokoro…",
        action: #selector(reinstallKokoroAction),
        keyEquivalent: ""
      )
      reinstall.target = self
      reinstall.isEnabled = installProgress == nil
      submenu.addItem(reinstall)

      let uninstall = NSMenuItem(
        title: "Désinstaller la voix Kokoro…",
        action: #selector(uninstallKokoroAction),
        keyEquivalent: ""
      )
      uninstall.target = self
      uninstall.isEnabled = installProgress == nil
      submenu.addItem(uninstall)
    } else {
      let title: String
      if let installProgress {
        title = "Installation de Kokoro… \(installProgress)"
      } else {
        title = "Installer la voix Kokoro… (~400 Mo)"
      }
      let install = NSMenuItem(
        title: title,
        action: #selector(installKokoroAction),
        keyEquivalent: ""
      )
      install.target = self
      install.isEnabled = installProgress == nil
      submenu.addItem(install)
    }

    submenu.addItem(.separator())
    let speedParent = NSMenuItem(title: "Vitesse de lecture", action: nil, keyEquivalent: "")
    let speedMenu = NSMenu()
    for value in [0.9, 1.0, 1.1] {
      let item = NSMenuItem(
        title: String(format: "%.1f×", value),
        action: #selector(selectSpeedAction(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = value
      item.state = abs(settings.kokoroSpeed - value) < 0.01 ? .on : .off
      speedMenu.addItem(item)
    }
    speedParent.submenu = speedMenu
    submenu.addItem(speedParent)

    submenu.addItem(.separator())

    let automatic = NSMenuItem(
      title: "Voix Apple : automatique (la meilleure)",
      action: #selector(selectVoiceAction(_:)),
      keyEquivalent: ""
    )
    automatic.target = self
    automatic.representedObject = ""
    automatic.state = settings.voiceIdentifier == nil ? .on : .off
    submenu.addItem(automatic)

    for voice in Speaker.installedFrenchVoices {
      let qualityMark: String
      switch voice.quality {
      case 3: qualityMark = " (premium)"
      case 2: qualityMark = " (améliorée)"
      default: qualityMark = ""
      }
      let item = NSMenuItem(
        title: "\(voice.name)\(qualityMark) — \(voice.language)",
        action: #selector(selectVoiceAction(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = voice.id
      item.state = settings.voiceIdentifier == voice.id ? .on : .off
      submenu.addItem(item)
    }

    if FrenchVoicePicker.needsBetterVoice(Speaker.installedFrenchVoices) {
      let hint = NSMenuItem(
        title: "Télécharger une voix Apple améliorée…",
        action: #selector(openSpeechSettingsAction),
        keyEquivalent: ""
      )
      hint.target = self
      submenu.addItem(hint)
    }

    parent.submenu = submenu
    return parent
  }

  private func kokoroStatusTitle() -> String? {
    switch KokoroService.shared.status {
    case .notInstalled:
      return nil
    case .stopped:
      return "Moteur Kokoro : arrêté"
    case .starting:
      return "Moteur Kokoro : démarrage…"
    case .ready:
      return "Moteur Kokoro : prêt"
    case .failed(let message):
      return "Moteur Kokoro : échec — \(String(message.prefix(50)))"
    }
  }

  private func activationMenu() -> NSMenuItem {
    let parent = NSMenuItem(title: "Touches d'activation", action: nil, keyEquivalent: "")
    let submenu = NSMenu()
    for option in ActivationModifiers.allCases {
      let item = NSMenuItem(
        title: option.menuTitle,
        action: #selector(selectActivationAction(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = option.rawValue
      item.state = settings.activationModifiers == option ? .on : .off
      submenu.addItem(item)
    }
    parent.submenu = submenu
    return parent
  }

  private func announceKeyMenu() -> NSMenuItem {
    let parent = NSMenuItem(title: "Touche d'annonce", action: nil, keyEquivalent: "")
    let submenu = NSMenu()
    for key in AnnouncementKey.allCases {
      let item = NSMenuItem(
        title: key.label,
        action: #selector(selectAnnounceKeyAction(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = key.rawValue
      item.state = settings.announcementKey == key ? .on : .off
      submenu.addItem(item)
    }
    parent.submenu = submenu
    return parent
  }

  private func permissionsMenu() -> NSMenuItem {
    let parent = NSMenuItem(title: FrenchStrings.menuPermissions, action: nil, keyEquivalent: "")
    let submenu = NSMenu()

    let accessibility = NSMenuItem(
      title: accessibilityItemTitle(),
      action: #selector(openAccessibilityAction),
      keyEquivalent: ""
    )
    accessibility.target = self
    submenu.addItem(accessibility)

    let screen = NSMenuItem(
      title: screenItemTitle(),
      action: #selector(openScreenRecordingAction),
      keyEquivalent: ""
    )
    screen.target = self
    submenu.addItem(screen)

    submenu.addItem(.separator())
    let request = NSMenuItem(
      title: "Demander les autorisations",
      action: #selector(requestPermissionsAction),
      keyEquivalent: ""
    )
    request.target = self
    submenu.addItem(request)

    parent.submenu = submenu
    return parent
  }

  private func accessibilityItemTitle() -> String {
    permissions.accessibilityGranted
      ? "Accessibilité : accordée"
      : "Accessibilité : à accorder…"
  }

  private func screenItemTitle() -> String {
    permissions.screenRecordingGranted
      ? "Enregistrement de l'écran : accordé"
      : "Enregistrement de l'écran : à accorder…"
  }

  private func statusMenuItem() -> NSMenuItem {
    let visual = VisualDescriber()
    var parts: [String] = []
    switch settings.voiceEngine {
    case .apple:
      parts.append("Voix : Apple \(Speaker.appleVoiceName)")
    case .kokoro:
      parts.append("Voix : Kokoro (\(kokoroStatusTitle() ?? "—"))")
    }
    switch visual.availability() {
    case .ready:
      parts.append("Modèle local : prêt")
    case .unavailable:
      parts.append("Modèle local : indisponible")
    }
    let item = NSMenuItem(title: parts.joined(separator: " · "), action: nil, keyEquivalent: "")
    item.isEnabled = false
    return item
  }

  // MARK: - Actions

  @objc private func describeWindowAction() {
    coordinator.describeWindow()
  }

  @objc private func repeatAction() {
    coordinator.repeatLast()
  }

  @objc private func detailsAction() {
    coordinator.moreDetails()
  }

  @objc private func toggleDetailAction() {
    settings.detail = settings.detail == .court ? .detaille : .court
    rebuildMenu()
  }

  @objc private func toggleRingAction() {
    settings.ringEnabled.toggle()
    rebuildMenu()
  }

  @objc private func toggleVisualAction() {
    settings.visualEnabled.toggle()
    rebuildMenu()
  }

  @objc private func toggleTranslateAction() {
    settings.translateEnglish.toggle()
    rebuildMenu()
  }

  @objc private func toggleAnnounceAction() {
    settings.announceChanges.toggle()
    changeWatcher.setEnabled(settings.announceChanges)
    rebuildMenu()
  }

  @objc private func toggleEarconsAction() {
    settings.earcons.toggle()
    if settings.earcons { Earcons.shared.play(.listening) }
    rebuildMenu()
  }

  @objc private func whereAmIAction() {
    coordinator.whereAmI()
  }

  @objc private func selectAnnounceKeyAction(_ sender: NSMenuItem) {
    guard let raw = sender.representedObject as? String,
      let key = AnnouncementKey(rawValue: raw)
    else { return }
    settings.announcementKey = key
    announceKeyWatcher.setMode(key)
    rebuildMenu()
  }

  @objc private func pauseAction() {
    coordinator.togglePause()
  }

  @objc private func nextAction() {
    coordinator.nextParagraph()
  }

  @objc private func selectVoiceAction(_ sender: NSMenuItem) {
    let identifier = sender.representedObject as? String ?? ""
    settings.voiceIdentifier = identifier.isEmpty ? nil : identifier
    settings.voiceEngine = .apple
    KokoroService.shared.shutdown()
    coordinator.reloadVoice()
    rebuildMenu()
  }

  @objc private func selectEngineAction(_ sender: NSMenuItem) {
    let engine = VoiceEngine(rawValue: sender.representedObject as? String ?? "") ?? .apple
    switch engine {
    case .apple:
      settings.voiceEngine = .apple
      KokoroService.shared.shutdown()
      coordinator.reloadVoice()
      rebuildMenu()
      coordinator.preview("Voix Apple. Le bouton Enregistrer se trouve en haut à droite.")
    case .kokoro:
      guard KokoroPaths.isInstalled else {
        installKokoroAction()
        return
      }
      settings.voiceEngine = .kokoro
      rebuildMenu()
      Task {
        do {
          try await KokoroService.shared.startIfNeeded()
          rebuildMenu()
          coordinator.preview(
            "Voix Kokoro. Le bouton Enregistrer se trouve en haut à droite, il enregistre vos modifications."
          )
        } catch {
          settings.voiceEngine = .apple
          rebuildMenu()
          showAlert(title: "Kokoro indisponible", message: error.localizedDescription)
        }
      }
    }
  }

  @objc private func selectActivationAction(_ sender: NSMenuItem) {
    guard let raw = sender.representedObject as? String,
      let option = ActivationModifiers(rawValue: raw)
    else { return }
    settings.activationModifiers = option
    watcher.setModifiers(option.eventFlags)
    statusItem?.button?.toolTip = "Maintenir \(option.label) et pointer pour écouter"
    rebuildMenu()
  }

  @objc private func selectSpeedAction(_ sender: NSMenuItem) {
    if let value = sender.representedObject as? Double {
      settings.kokoroSpeed = value
    }
    rebuildMenu()
  }

  @objc private func installKokoroAction() {
    runKokoroInstall(selectAfter: true)
  }

  @objc private func reinstallKokoroAction() {
    runKokoroInstall(selectAfter: settings.voiceEngine == .kokoro)
  }

  private func runKokoroInstall(selectAfter: Bool) {
    guard installProgress == nil else { return }
    installProgress = "préparation…"
    rebuildMenu()

    Task {
      do {
        KokoroService.shared.shutdown()
        try await KokoroInstaller.install { line in
          Task { @MainActor in
            let now = Date()
            guard now.timeIntervalSince(self.lastMenuRebuild) > 0.4 else { return }
            self.lastMenuRebuild = now
            self.installProgress = String(line.prefix(48))
            self.rebuildMenu()
          }
        }
        installProgress = nil
        KokoroService.shared.refreshInstallationState()
        if selectAfter {
          settings.voiceEngine = .kokoro
          try await KokoroService.shared.startIfNeeded()
          coordinator.preview(
            "La voix Kokoro est installée. Le bouton Enregistrer se trouve en haut à droite."
          )
        }
        rebuildMenu()
      } catch {
        installProgress = nil
        KokoroService.shared.refreshInstallationState()
        rebuildMenu()
        showAlert(
          title: "Installation de Kokoro impossible",
          message: "\(error.localizedDescription)\n\nJournal : \(KokoroPaths.logFile.path)"
        )
      }
    }
  }

  @objc private func uninstallKokoroAction() {
    guard installProgress == nil else { return }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Désinstaller la voix Kokoro ?"
    alert.informativeText = """
      Cela supprime l'environnement Python local et son serveur (~670 Mo). \
      Le modèle téléchargé dans le cache Hugging Face reste en place. \
      VocalAI reviendra à la voix Apple.
      """
    alert.addButton(withTitle: "Désinstaller")
    alert.addButton(withTitle: "Annuler")
    guard alert.runModal() == .alertFirstButtonReturn else { return }

    KokoroService.shared.shutdown()
    KokoroInstaller.uninstall()
    KokoroService.shared.refreshInstallationState()
    settings.voiceEngine = .apple
    coordinator.reloadVoice()
    rebuildMenu()
  }

  private func showAlert(title: String, message: String) {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.alertStyle = .warning
    alert.addButton(withTitle: "OK")
    alert.runModal()
  }

  @objc private func openAccessibilityAction() {
    permissions.openAccessibilitySettings()
  }

  @objc private func openScreenRecordingAction() {
    permissions.openScreenRecordingSettings()
  }

  @objc private func openSpeechSettingsAction() {
    permissions.openSpeechSettings()
  }

  @objc private func requestPermissionsAction() {
    permissions.requestAll()
  }

  @objc private func quitAction() {
    NSApp.terminate(nil)
  }

  // MARK: - Onboarding

  private func showOnboardingIfNeeded() {
    guard !permissions.accessibilityGranted || !permissions.screenRecordingGranted else {
      return
    }
    // Ask macOS directly: this both registers the app against its current
    // signature and shows the native prompt for each missing permission.
    permissions.requestAll()

    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self else { return }
      guard !self.permissions.accessibilityGranted || !self.permissions.screenRecordingGranted
      else {
        return
      }
      NSApp.activate(ignoringOtherApps: true)
      let alert = NSAlert()
      alert.messageText = "VocalAI a besoin de deux autorisations"
      alert.informativeText = FrenchStrings.permissionIntro
      alert.alertStyle = .informational
      alert.addButton(withTitle: "Ouvrir Accessibilité")
      alert.addButton(withTitle: "Ouvrir Enregistrement de l'écran")
      alert.addButton(withTitle: "Plus tard")

      let response = alert.runModal()
      switch response {
      case .alertFirstButtonReturn:
        self.permissions.openAccessibilitySettings()
      case .alertSecondButtonReturn:
        self.permissions.openScreenRecordingSettings()
      default:
        break
      }
    }
  }

  private func updateStatusIcon(for state: DescriptionCoordinator.State) {
    switch state {
    case .idle:
      statusItem?.button?.image = StatusGlyph.reticle()
    case .listening:
      statusItem?.button?.image = StatusGlyph.listening()
    case .thinking, .speaking:
      let symbol = state == .thinking ? "ellipsis.circle" : "waveform"
      statusItem?.button?.image = NSImage(
        systemSymbolName: symbol,
        accessibilityDescription: "VocalAI"
      )
    }
  }
}
