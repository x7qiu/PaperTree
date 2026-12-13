// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "PaperTree",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "PaperTree", targets: ["PaperTree"])],
  targets: [
    .systemLibrary(name: "CSQLite"),
    .target(name: "PaperTreeCore", dependencies: ["CSQLite"]),
    .executableTarget(name: "PaperTree", dependencies: ["PaperTreeCore"]),
    .testTarget(name: "PaperTreeTests", dependencies: ["PaperTreeCore"]),
  ], swiftLanguageModes: [.v5]
)
