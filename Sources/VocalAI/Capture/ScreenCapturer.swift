import AppKit
import CoreGraphics
import ScreenCaptureKit
import VocalAICore

enum CaptureError: LocalizedError {
  case noPermission
  case noDisplay
  case failed(String)

  var errorDescription: String? {
    switch self {
    case .noPermission: return FrenchStrings.permissionMissingScreen
    case .noDisplay: return FrenchStrings.noScreen
    case .failed(let message): return message
    }
  }
}

/// Captures a rectangle of the screen through ScreenCaptureKit.
/// The whole display is grabbed then cropped in pixels, which avoids all the
/// ambiguity around `sourceRect` coordinates on multi-monitor setups.
@MainActor
final class ScreenCapturer {
  private var cachedContent: SCShareableContent?
  private var cachedAt = Date.distantPast

  func capture(rect: CGRect, displayID: CGDirectDisplayID?) async throws -> CGImage {
    guard CGPreflightScreenCaptureAccess() else { throw CaptureError.noPermission }

    let content = try await shareableContent()
    guard let display = pickDisplay(in: content, rect: rect, displayID: displayID) else {
      throw CaptureError.noDisplay
    }

    let ownApplications = content.applications.filter {
      $0.bundleIdentifier == Bundle.main.bundleIdentifier
    }
    let filter = SCContentFilter(
      display: display,
      excludingApplications: ownApplications,
      exceptingWindows: []
    )

    let configuration = SCStreamConfiguration()
    configuration.width = display.width
    configuration.height = display.height
    configuration.showsCursor = false
    configuration.capturesAudio = false
    configuration.queueDepth = 1

    let fullImage: CGImage
    do {
      fullImage = try await SCScreenshotManager.captureImage(
        contentFilter: filter,
        configuration: configuration
      )
    } catch {
      throw CaptureError.failed(FrenchStrings.captureFailed)
    }

    let displayFrame = display.frame
    let scale =
      displayFrame.width > 0
      ? Double(display.width) / Double(displayFrame.width)
      : 1
    let pixelRect = CursorRegion.pixelRect(for: rect, displayFrame: displayFrame, scale: scale)
    let bounds = CGRect(x: 0, y: 0, width: fullImage.width, height: fullImage.height)
    let clamped = CursorRegion.clamp(pixelRect, to: bounds).integral

    guard clamped.width >= 2, clamped.height >= 2,
      let cropped = fullImage.cropping(to: clamped)
    else {
      return fullImage
    }
    return cropped
  }

  func invalidateCache() {
    cachedContent = nil
    cachedAt = .distantPast
  }

  private func shareableContent() async throws -> SCShareableContent {
    if let cachedContent, Date().timeIntervalSince(cachedAt) < 5 {
      return cachedContent
    }
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: true
      )
      cachedContent = content
      cachedAt = Date()
      return content
    } catch {
      throw CaptureError.failed(FrenchStrings.captureFailed)
    }
  }

  private func pickDisplay(
    in content: SCShareableContent,
    rect: CGRect,
    displayID: CGDirectDisplayID?
  ) -> SCDisplay? {
    if let displayID, let match = content.displays.first(where: { $0.displayID == displayID }) {
      return match
    }
    let center = CGPoint(x: rect.midX, y: rect.midY)
    return content.displays.first { $0.frame.contains(center) } ?? content.displays.first
  }
}

/// Keeps images small enough for an on-device model on an 8 GB machine.
enum ImagePreparer {
  static func downscale(_ image: CGImage, maxDimension: Int = 1280) -> CGImage {
    let longest = max(image.width, image.height)
    guard longest > maxDimension else { return image }

    let ratio = Double(maxDimension) / Double(longest)
    let width = max(1, Int((Double(image.width) * ratio).rounded()))
    let height = max(1, Int((Double(image.height) * ratio).rounded()))

    guard
      let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )
    else { return image }

    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage() ?? image
  }
}
