import AppKit
import ApplicationServices

/// Screen Recording and Accessibility are the two gates this app lives behind.
@MainActor
final class PermissionCenter {
  static let shared = PermissionCenter()

  var screenRecordingGranted: Bool {
    CGPreflightScreenCaptureAccess()
  }

  var accessibilityGranted: Bool {
    AXIsProcessTrusted()
  }

  func requestScreenRecording() {
    CGRequestScreenCaptureAccess()
  }

  func requestAccessibility() {
    let options =
      [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    AXIsProcessTrustedWithOptions(options)
  }

  func requestAll() {
    if !accessibilityGranted { requestAccessibility() }
    if !screenRecordingGranted { requestScreenRecording() }
  }

  func openAccessibilitySettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
  }

  func openScreenRecordingSettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
  }

  func openSpeechSettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
  }

  private func open(_ string: String) {
    guard let url = URL(string: string) else { return }
    NSWorkspace.shared.open(url)
  }
}
