import AppKit
import Foundation

enum KokoroError: LocalizedError {
  case notInstalled
  case noPython
  case startFailed(String)
  case notReady
  case badResponse(Int)
  case installFailed(String)

  var errorDescription: String? {
    switch self {
    case .notInstalled:
      return "La voix Kokoro n'est pas installée."
    case .noPython:
      return "Python 3.11 est introuvable. Installe-le avec : brew install python@3.11"
    case .startFailed(let message):
      return "Le moteur Kokoro n'a pas démarré : \(message)"
    case .notReady:
      return "Le moteur Kokoro n'est pas prêt."
    case .badResponse(let code):
      return "Le moteur Kokoro a répondu \(code)."
    case .installFailed(let message):
      return "Installation de Kokoro impossible : \(message)"
    }
  }
}

/// Owns the long-lived Python/MLX process that speaks with Kokoro.
/// Model stays in memory; each sentence costs roughly 0.3 s.
@MainActor
final class KokoroService {
  static let shared = KokoroService()

  enum Status: Equatable {
    case notInstalled
    case stopped
    case starting
    case ready
    case failed(String)
  }

  private(set) var status: Status = .notInstalled {
    didSet { if status != oldValue { onStatusChange?(status) } }
  }
  var onStatusChange: ((Status) -> Void)?

  private var process: Process?
  private var port: Int?
  private var stdoutBuffer = ""
  private var stderrBuffer = ""
  private var startTask: Task<Void, Error>?
  private var waiters: [CheckedContinuation<Int, Error>] = []

  let voice = "ff_siwis"
  let sampleRate = 24000

  private init() {
    status = KokoroPaths.isInstalled ? .stopped : .notInstalled
  }

  var isReady: Bool { status == .ready && port != nil }

  // MARK: - Lifecycle

  func startIfNeeded() async throws {
    if isReady { return }
    if let startTask {
      try await startTask.value
      return
    }
    guard KokoroPaths.isInstalled else {
      status = .notInstalled
      throw KokoroError.notInstalled
    }
    KokoroPaths.refreshServerScript()
    let task = Task { try await self.launch() }
    startTask = task
    defer { startTask = nil }
    try await task.value
  }

  private func launch() async throws {
    status = .starting
    let python = KokoroPaths.venvPython
    guard FileManager.default.isExecutableFile(atPath: python.path) else {
      status = .failed("environnement Python absent")
      throw KokoroError.notInstalled
    }
    let script = KokoroPaths.serverScript
    guard FileManager.default.fileExists(atPath: script.path) else {
      status = .failed("script serveur absent")
      throw KokoroError.startFailed("script serveur absent")
    }

    let process = Process()
    process.executableURL = python
    process.arguments = [script.path, "--port", "0", "--voice", voice, "--lang", "f"]
    process.currentDirectoryURL = KokoroPaths.root

    var environment = ProcessInfo.processInfo.environment
    environment["HF_HUB_DISABLE_PROGRESS_BARS"] = "1"
    environment["PYTHONUNBUFFERED"] = "1"
    environment["TOKENIZERS_PARALLELISM"] = "false"
    process.environment = environment

    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    self.process = process
    self.stdoutBuffer = ""
    self.stderrBuffer = ""

    outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty else { return }
      let text = String(decoding: data, as: UTF8.self)
      Task { @MainActor in self?.consumeStdout(text) }
    }
    errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty else { return }
      let text = String(decoding: data, as: UTF8.self)
      Task { @MainActor in self?.consumeStderr(text) }
    }
    process.terminationHandler = { [weak self] finished in
      Task { @MainActor in
        guard let self else { return }
        self.port = nil
        if case .failed = self.status { return }
        if self.status != .stopped {
          self.status = .failed("processus arrêté (\(finished.terminationStatus))")
        }
      }
    }

    do {
      try process.run()
    } catch {
      status = .failed(error.localizedDescription)
      throw KokoroError.startFailed(error.localizedDescription)
    }

    // The script prints {"port": N} once the model is loaded.
    let port = try await waitForPort(timeout: 180)
    self.port = port
    try await waitForHealth(port: port, timeout: 60)
    status = .ready
  }

  func shutdown() {
    process?.terminationHandler = nil
    process?.terminate()
    process = nil
    port = nil
    if status != .notInstalled { status = .stopped }
  }

  /// Re-reads the installation from disk, after an install or an uninstall.
  func refreshInstallationState() {
    if KokoroPaths.isInstalled {
      if status == .notInstalled { status = .stopped }
    } else {
      shutdown()
      status = .notInstalled
    }
  }

  private func waitForPort(timeout: TimeInterval) async throws -> Int {
    if let port { return port }
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if let port { return port }
      if case .failed(let message) = status { throw KokoroError.startFailed(message) }
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    throw KokoroError.startFailed("délai dépassé au démarrage")
  }

  private func waitForHealth(port: Int, timeout: TimeInterval) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if await health(port: port) { return }
      try await Task.sleep(nanoseconds: 300_000_000)
    }
    throw KokoroError.startFailed("le serveur ne répond pas")
  }

  private func health(port: Int) async -> Bool {
    guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 2
    do {
      let (_, response) = try await URLSession.shared.data(for: request)
      return (response as? HTTPURLResponse)?.statusCode == 200
    } catch {
      return false
    }
  }

  private func consumeStdout(_ text: String) {
    stdoutBuffer += text
    while let newline = stdoutBuffer.firstIndex(of: "\n") {
      let line = String(stdoutBuffer[stdoutBuffer.startIndex..<newline])
      stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...newline)
      handleStatusLine(line)
    }
    if !stdoutBuffer.isEmpty {
      handleStatusLine(stdoutBuffer)
    }
  }

  private func handleStatusLine(_ line: String) {
    guard line.contains("\"port\"") else { return }
    struct Ready: Decodable { let port: Int }
    guard let data = line.data(using: .utf8),
      let ready = try? JSONDecoder().decode(Ready.self, from: data)
    else { return }
    port = ready.port
  }

  private func consumeStderr(_ text: String) {
    stderrBuffer += text
    if stderrBuffer.count > 8000 {
      stderrBuffer = String(stderrBuffer.suffix(4000))
    }
    KokoroPaths.appendLog(text)
  }

  // MARK: - Synthesis

  private struct SpeakRequest: Encodable {
    let text: String
    let speed: Double
  }

  func synthesize(_ text: String, speed: Double) async throws -> Data {
    guard isReady, let port else { throw KokoroError.notReady }
    guard let url = URL(string: "http://127.0.0.1:\(port)/speak") else {
      throw KokoroError.notReady
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 60
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(SpeakRequest(text: text, speed: speed))

    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw KokoroError.notReady }
    guard http.statusCode == 200, !data.isEmpty else {
      throw KokoroError.badResponse(http.statusCode)
    }
    return data
  }

  func lastStderr() -> String {
    stderrBuffer
  }
}

enum KokoroPaths {
  static var root: URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory())
    return base.appendingPathComponent("VocalAI/kokoro", isDirectory: true)
  }

  static var venv: URL { root.appendingPathComponent("venv", isDirectory: true) }
  static var serverScript: URL { root.appendingPathComponent("kokoro_server.py") }
  static var marker: URL { root.appendingPathComponent("installed.json") }
  static var logFile: URL { root.appendingPathComponent("kokoro.log") }

  static var isInstalled: Bool {
    FileManager.default.fileExists(atPath: marker.path)
      && FileManager.default.fileExists(atPath: serverScript.path)
      && FileManager.default.isExecutableFile(atPath: venvPython.path)
  }

  static var venvPython: URL { venv.appendingPathComponent("bin/python3") }

  static func pythonExecutable() throws -> URL {
    let candidates = [
      "/opt/homebrew/opt/python@3.11/bin/python3.11",
      "/opt/homebrew/bin/python3.11",
      "/usr/local/bin/python3.11",
      "/usr/local/opt/python@3.11/bin/python3.11",
    ]
    for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
      return URL(fileURLWithPath: candidate)
    }
    let fallback = URL(fileURLWithPath: "/usr/bin/python3")
    if FileManager.default.isExecutableFile(atPath: fallback.path) {
      let version = shell("/usr/bin/python3", ["--version"])
      if version.contains("3.1") || version.contains("3.9") {
        throw KokoroError.noPython
      }
      return fallback
    }
    throw KokoroError.noPython
  }

  /// Keeps the installed helper in sync with the app bundle after a rebuild.
  static func refreshServerScript() {
    guard let bundled = Bundle.main.url(forResource: "kokoro_server", withExtension: "py"),
      let newData = try? Data(contentsOf: bundled)
    else { return }
    if let current = try? Data(contentsOf: serverScript), current == newData { return }
    try? newData.write(to: serverScript, options: .atomic)
  }

  static func killStaleServers() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
    process.arguments = ["-f", serverScript.path]
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    try? process.run()
    process.waitUntilExit()
  }

  static func appendLog(_ text: String) {
    let line = "[\(Date())] \(text)"
    if let handle = try? FileHandle(forWritingTo: logFile) {
      handle.seekToEndOfFile()
      handle.write(Data(line.utf8))
      try? handle.close()
    } else {
      try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      try? line.write(to: logFile, atomically: true, encoding: .utf8)
    }
  }

  static func shell(_ path: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
      try process.run()
      process.waitUntilExit()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      return String(decoding: data, as: UTF8.self)
    } catch {
      return ""
    }
  }
}
