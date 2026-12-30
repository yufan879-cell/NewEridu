// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "NewEridu", platforms: [.macOS(.v14)], targets: [.executableTarget(name: "Eridu", path: "Sources/Eridu")])
