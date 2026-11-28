import CoreGraphics
import Foundation
import Vision
import VocalAICore

/// Vision OCR, used when the accessibility tree has no text to offer
/// (pictures of text, canvas, PDFs without accessibility, web views).
final class TextRecognizer: @unchecked Sendable {
  func recognize(image: CGImage, origin: CGPoint, scale: Double) async -> [TextLine] {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(returning: Self.perform(image: image, origin: origin, scale: scale))
      }
    }
  }

  private static func perform(image: CGImage, origin: CGPoint, scale: Double) -> [TextLine] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = ["fr-FR", "en-US"]

    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return []
    }

    let width = CGFloat(image.width) / CGFloat(max(scale, 1))
    let height = CGFloat(image.height) / CGFloat(max(scale, 1))
    let observations = request.results ?? []

    let lines: [TextLine] = observations.compactMap { observation in
      guard let candidate = observation.topCandidates(1).first else { return nil }
      let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return nil }
      let box = observation.boundingBox
      let rect = PointerRect(
        x: Double(origin.x) + Double(box.minX) * Double(width),
        y: Double(origin.y) + (1 - Double(box.maxY)) * Double(height),
        width: Double(box.width) * Double(width),
        height: Double(box.height) * Double(height)
      )
      return TextLine(text: text, rect: rect)
    }

    return lines.sorted {
      if abs($0.rect.y - $1.rect.y) > 4 { return $0.rect.y < $1.rect.y }
      return $0.rect.x < $1.rect.x
    }
  }
}
