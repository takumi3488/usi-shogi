// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "UsiShogiFeature",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    // Products define the executables and libraries a package produces, making them visible to other packages.
    .library(
      name: "UsiShogiFeature",
      targets: ["UsiShogiFeature"]
    ),
    .library(
      name: "ShogiCore",
      targets: ["ShogiCore"]
    ),
    .library(name: "USIEngine", targets: ["USIEngine"]),
  ],
  targets: [
    .target(name: "USIEngine"),
    .target(
      name: "ShogiCore"
    ),
    .target(
      name: "UsiShogiFeature",
      dependencies: ["ShogiCore", "USIEngine"],
      exclude: ["Sound/NOTICE.md"],
      resources: [.copy("Sound/piece.caf")]
    ),
    .testTarget(
      name: "USIEngineTests",
      dependencies: ["USIEngine"]
    ),
    .testTarget(
      name: "ShogiCoreTests",
      dependencies: ["ShogiCore"],
      resources: [.copy("Fixtures")]
    ),
    .testTarget(
      name: "UsiShogiFeatureTests",
      dependencies: ["UsiShogiFeature", "ShogiCore", "USIEngine"]
    ),
  ],
  swiftLanguageModes: [.v6]
)
