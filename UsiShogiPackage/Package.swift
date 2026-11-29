// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "UsiShogiFeature",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "UsiShogiFeature", targets: ["UsiShogiFeature"]),
    .library(name: "USIEngine", targets: ["USIEngine"]),
  ],
  targets: [
    .target(name: "USIEngine"),
    .target(
      name: "UsiShogiFeature",
      dependencies: ["USIEngine"]
    ),
    .testTarget(
      name: "USIEngineTests",
      dependencies: ["USIEngine"]
    ),
    .testTarget(
      name: "UsiShogiFeatureTests",
      dependencies: ["UsiShogiFeature"]
    ),
  ],
)
