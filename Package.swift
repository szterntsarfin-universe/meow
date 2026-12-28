// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Meow",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Updates for the signed app people download . It does nothing in a build from
        // source: Meow starts it only when the app's Info.plist names a feed and a key (Updates.swift).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
    ],
    targets: [
        .executableTarget(
            name: "Meow",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Meow",
            // In Meow.app the framework sits in Contents/Frameworks (scripts/bundle.sh puts it there); a bare
            // build (the end-to-end tests run one) finds it beside the executable.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path"])]
        )
    ]
)
