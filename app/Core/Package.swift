// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "MarginCore",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [.library(name: "MarginCore", targets: ["MarginCore"])],
  targets: [
    .target(name: "MarginCore"),
    .testTarget(name: "MarginCoreTests", dependencies: ["MarginCore"]),
  ],
  swiftLanguageModes: [.v5]
)
