// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "VocalAI",
  defaultLocalization: "fr",
  platforms: [.macOS("27.0")],
  products: [
    .executable(name: "VocalAI", targets: ["VocalAI"]),
    .library(name: "VocalAICore", targets: ["VocalAICore"]),
  ],
  targets: [
    .target(
      name: "VocalAICore",
      path: "Sources/VocalAICore"
    ),
    .executableTarget(
      name: "VocalAI",
      dependencies: ["VocalAICore"],
      path: "Sources/VocalAI",
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("ApplicationServices"),
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("FoundationModels"),
        .linkedFramework("Vision"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("Carbon"),
      ]
    ),
    .testTarget(
      name: "VocalAICoreTests",
      dependencies: ["VocalAICore"],
      path: "Tests/VocalAICoreTests"
    ),
  ],
  swiftLanguageModes: [.v5]
)
