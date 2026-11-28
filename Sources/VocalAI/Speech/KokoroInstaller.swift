import Foundation

/// One-time setup: a private Python 3.11 environment with mlx-audio, plus the
/// Kokoro weights and the server script, all under Application Support.
enum KokoroInstaller {
  struct Step {
    let title: String
    let arguments: [String]
    let executable: URL
  }

  static func install(progress: @escaping @Sendable (String) -> Void) async throws {
    let fm = FileManager.default
    try fm.createDirectory(at: KokoroPaths.root, withIntermediateDirectories: true)

    let python = try KokoroPaths.pythonExecutable()
    progress("Python : \(python.path)")
    KokoroPaths.appendLog("installation: \(python.path)")

    if !fm.isExecutableFile(atPath: KokoroPaths.venvPython.path) {
      progress("Création de l'environnement Python…")
      try await run(
        executable: python,
        arguments: ["-m", "venv", KokoroPaths.venv.path],
        progress: progress
      )
    }

    let venvPython = KokoroPaths.venvPython

    progress("Installation de mlx-audio (quelques minutes)…")
    let pipArguments = [
      "-m", "pip", "install", "--disable-pip-version-check", "-q",
      "mlx-audio", "misaki", "phonemizer", "espeakng-loader",
    ]
    try await run(executable: venvPython, arguments: pipArguments, progress: progress)

    progress("Téléchargement du modèle Kokoro…")
    try await run(
      executable: venvPython,
      arguments: [
        "-c",
        """
        from mlx_audio.tts.utils import load_model
        load_model('mlx-community/Kokoro-82M-bf16')
        print('modèle prêt')
        """,
      ],
      progress: progress
    )

    guard let bundled = Bundle.main.url(forResource: "kokoro_server", withExtension: "py") else {
      throw KokoroError.installFailed(
        "kokoro_server.py manque dans l'application. Reconstruis avec ./build-app.sh."
      )
    }
    if fm.fileExists(atPath: KokoroPaths.serverScript.path) {
      try fm.removeItem(at: KokoroPaths.serverScript)
    }
    try fm.copyItem(at: bundled, to: KokoroPaths.serverScript)

    let marker = """
      {"installed": "\(ISO8601DateFormatter().string(from: Date()))", "voice": "ff_siwis", "model": "mlx-community/Kokoro-82M-bf16"}
      """
    try marker.write(to: KokoroPaths.marker, atomically: true, encoding: .utf8)
    progress("Voix Kokoro prête.")
    KokoroPaths.appendLog("installation terminée")
  }

  static func uninstall() {
    try? FileManager.default.removeItem(at: KokoroPaths.root)
  }

  private static func run(
    executable: URL,
    arguments: [String],
    progress: @escaping @Sendable (String) -> Void
  ) async throws {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments

    var environment = ProcessInfo.processInfo.environment
    environment["HF_HUB_DISABLE_PROGRESS_BARS"] = "1"
    environment["PIP_DISABLE_PIP_VERSION_CHECK"] = "1"
    environment["PYTHONUNBUFFERED"] = "1"
    process.environment = environment

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    final class LineBuffer: @unchecked Sendable {
      var data = Data()
    }
    let buffer = LineBuffer()

    pipe.fileHandleForReading.readabilityHandler = { handle in
      let chunk = handle.availableData
      guard !chunk.isEmpty else { return }
      buffer.data.append(chunk)
      while let newline = buffer.data.firstIndex(of: 10) {
        let line = String(decoding: buffer.data[..<newline], as: UTF8.self)
        buffer.data.removeSubrange(0...newline)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { continue }
        if trimmed.count < 200 {
          progress(trimmed)
        }
      }
    }

    try process.run()
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      process.terminationHandler = { _ in continuation.resume() }
    }
    pipe.fileHandleForReading.readabilityHandler = nil

    guard process.terminationStatus == 0 else {
      KokoroPaths.appendLog(
        "échec \(executable.lastPathComponent) \(arguments.joined(separator: " "))")
      throw KokoroError.installFailed(
        "\(executable.lastPathComponent) a échoué (code \(process.terminationStatus)). Voir \(KokoroPaths.logFile.path)"
      )
    }
  }
}
