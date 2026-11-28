import AVFoundation
import Foundation
import VocalAICore

enum VoiceEngine: String, CaseIterable, Sendable {
  case apple
  case kokoro

  var label: String {
    switch self {
    case .apple: return "Apple"
    case .kokoro: return "Kokoro"
    }
  }
}

/// Speaks French, always. Two engines behind one interface:
/// the system voice (instant) and Kokoro (neural, ~0.3 s per sentence).
@MainActor
final class Speaker {
  private let synthesizer = AVSpeechSynthesizer()
  private var stateTimer: Timer?
  private var currentVoice: AVSpeechSynthesisVoice?
  private(set) var isSpeaking = false
  var onSpeakingChanged: ((Bool) -> Void)?

  // Kokoro queue
  private var queue: [String] = []
  private var processingTask: Task<Void, Never>?
  private var generation = 0
  private var player: AVAudioPlayer?

  init() {
    reloadVoice()
  }

  // MARK: - Voices

  static var installedFrenchVoices: [VoiceInfo] {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.lowercased().hasPrefix("fr") }
      .map {
        VoiceInfo(
          id: $0.identifier,
          name: $0.name,
          language: $0.language,
          quality: qualityValue($0.quality)
        )
      }
      .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
  }

  static var availableVoiceInfos: [VoiceInfo] {
    AVSpeechSynthesisVoice.speechVoices().map {
      VoiceInfo(
        id: $0.identifier,
        name: $0.name,
        language: $0.language,
        quality: qualityValue($0.quality)
      )
    }
  }

  private static func qualityValue(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
    switch quality {
    case .premium: return 3
    case .enhanced: return 2
    default: return 1
    }
  }

  func reloadVoice() {
    if let identifier = Settings.shared.voiceIdentifier,
      let voice = AVSpeechSynthesisVoice(identifier: identifier)
    {
      currentVoice = voice
      return
    }
    let voices = Self.installedFrenchVoices
    if let best = FrenchVoicePicker.best(in: voices),
      let voice = AVSpeechSynthesisVoice(identifier: best.id)
    {
      currentVoice = voice
    } else {
      currentVoice = AVSpeechSynthesisVoice(language: "fr-FR")
    }
  }

  var engine: VoiceEngine { Settings.shared.voiceEngine }

  /// Label for the Apple voice, independent of the selected engine.
  static var appleVoiceName: String {
    let voices = installedFrenchVoices
    if let identifier = Settings.shared.voiceIdentifier,
      let match = voices.first(where: { $0.id == identifier })
    {
      return match.name
    }
    return FrenchVoicePicker.best(in: voices)?.name ?? "voix système"
  }

  var voiceName: String {
    if engine == .kokoro {
      return KokoroService.shared.isReady ? "Kokoro (ff_siwis)" : "Kokoro (démarrage…)"
    }
    return currentVoice?.name ?? "Voix française du système"
  }

  // MARK: - Public API

  func speak(_ text: String) {
    stop()
    enqueue(text)
  }

  func enqueue(_ text: String) {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return }

    if engine == .kokoro, KokoroService.shared.isReady {
      queue.append(clean)
      setSpeaking(true)
      startQueueIfNeeded()
    } else {
      appleEnqueue(clean)
    }
  }

  /// Pauses or resumes whatever is currently being said, whichever engine.
  func togglePause() {
    if synthesizer.isSpeaking {
      if synthesizer.isPaused {
        synthesizer.continueSpeaking()
      } else {
        synthesizer.pauseSpeaking(at: .word)
      }
      return
    }
    if let player {
      if player.isPlaying {
        player.pause()
      } else {
        player.play()
      }
    }
  }

  func stop() {
    generation += 1
    queue.removeAll()
    processingTask?.cancel()
    processingTask = nil
    player?.stop()
    player = nil
    if synthesizer.isSpeaking {
      synthesizer.stopSpeaking(at: .immediate)
    }
    stateTimer?.invalidate()
    stateTimer = nil
    setSpeaking(false)
  }

  // MARK: - Kokoro queue

  private func startQueueIfNeeded() {
    guard processingTask == nil else { return }
    let gen = generation
    processingTask = Task { [weak self] in
      guard let self else { return }
      await self.drainQueue(generation: gen)
      if self.generation == gen {
        self.processingTask = nil
        if self.queue.isEmpty {
          self.setSpeaking(false)
        }
      }
    }
  }

  private func drainQueue(generation gen: Int) async {
    while gen == generation, !queue.isEmpty {
      let text = queue.removeFirst()
      do {
        let data = try await KokoroService.shared.synthesize(
          text,
          speed: Settings.shared.speechRate
        )
        if gen != generation || Task.isCancelled { return }
        try await play(data, generation: gen)
      } catch is CancellationError {
        return
      } catch {
        KokoroPaths.appendLog("kokoro: \(error.localizedDescription)")
        appleEnqueue(text)
      }
    }
  }

  private func play(_ data: Data, generation gen: Int) async throws {
    guard gen == generation else { throw CancellationError() }
    let audioPlayer = try AVAudioPlayer(data: data)
    audioPlayer.prepareToPlay()
    guard audioPlayer.play() else {
      throw KokoroError.badResponse(0)
    }
    player = audioPlayer
    while true {
      if gen != generation || Task.isCancelled {
        audioPlayer.stop()
        throw CancellationError()
      }
      if !audioPlayer.isPlaying {
        // Paused players report isPlaying == false; only stop when the clip ended.
        if audioPlayer.currentTime >= audioPlayer.duration - 0.05 {
          break
        }
      }
      try await Task.sleep(nanoseconds: 40_000_000)
    }
    player = nil
  }

  // MARK: - Apple engine

  private func appleEnqueue(_ text: String) {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return }
    let utterance = AVSpeechUtterance(string: clean)
    utterance.voice = currentVoice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(Settings.shared.speechRate)
    utterance.pitchMultiplier = 1.0
    utterance.volume = 1.0
    utterance.postUtteranceDelay = 0.02
    synthesizer.speak(utterance)
    setSpeaking(true)
    startPolling()
  }

  private func startPolling() {
    stateTimer?.invalidate()
    var skip = 2
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        if skip > 0 {
          skip -= 1
          return
        }
        if !self.synthesizer.isSpeaking && !self.synthesizer.isPaused && self.queue.isEmpty {
          self.stateTimer?.invalidate()
          self.stateTimer = nil
          self.setSpeaking(false)
        }
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    stateTimer = timer
  }

  private func setSpeaking(_ value: Bool) {
    guard value != isSpeaking else { return }
    isSpeaking = value
    onSpeakingChanged?(value)
  }
}
