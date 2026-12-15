// swift-tools-version: 5.10
import PackageDescription

var products: [Product] = [
  .library(name: "MateCore", targets: ["MateCore"]),
  .executable(name: "mergemate-cli", targets: ["MateCLI"]),
]
var targets: [Target] = [
  .target(name: "MateCore"), .executableTarget(name: "MateCLI", dependencies: ["MateCore"]),
]
#if os(macOS)
  products.append(.executable(name: "MergeMate", targets: ["MergeMate"]))
  targets += [
    .executableTarget(name: "MergeMate", dependencies: ["MateCore"]),
    .testTarget(name: "MergeMateTests", dependencies: ["MergeMate", "MateCore"]),
  ]
#endif
let package = Package(
  name: "MergeMate", platforms: [.macOS(.v14)], products: products, targets: targets)
