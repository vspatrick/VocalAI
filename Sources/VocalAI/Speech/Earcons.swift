import AVFoundation
import Foundation

/// Short tones that say "I am listening" / "I stopped" without any visual cue.
/// Two pure sine notes, 70 ms, generated once and replayed from memory.
@MainActor
final class Earcons {
  static let shared = Earcons()

  enum Cue {
    case listening
    case stopped
  }

  private var cache: [Int: Data] = [:]
  private var players: [AVAudioPlayer] = []

  func play(_ cue: Cue) {
    guard Settings.shared.earcons else { return }

    let frequency = cue == .listening ? 880.0 : 520.0
    let key = Int(frequency)

    let data: Data
    if let cached = cache[key] {
      data = cached
    } else {
      data = Self.makeTone(frequency: frequency, duration: 0.07)
      cache[key] = data
    }

    guard let player = try? AVAudioPlayer(data: data) else { return }
    player.volume = cue == .listening ? 0.22 : 0.16
    player.play()
    players.append(player)
    if players.count > 4 {
      players.removeFirst(players.count - 4)
    }
  }

  private static func makeTone(frequency: Double, duration: Double) -> Data {
    let sampleRate = 44_100.0
    let sampleCount = Int(sampleRate * duration)
    var samples = [Int16](repeating: 0, count: sampleCount)

    for index in 0..<sampleCount {
      let time = Double(index) / sampleRate
      let attack = min(1.0, time / 0.008)
      let release = min(1.0, (duration - time) / 0.02)
      let envelope = max(0, min(attack, release))
      let value = sin(2 * Double.pi * frequency * time) * envelope * 0.55
      samples[index] = Int16(value * 32_767)
    }

    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    data.append(contentsOf: Array("RIFF".utf8))
    append(UInt32(36 + sampleCount * 2))
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))  // PCM
    append(UInt16(1))  // mono
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: Array("data".utf8))
    append(UInt32(sampleCount * 2))
    for sample in samples {
      withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
    }
    return data
  }
}
