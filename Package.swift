// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Meow",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "Meow", path: "Sources/Meow")]
)
