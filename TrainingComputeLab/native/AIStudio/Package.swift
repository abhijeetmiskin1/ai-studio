// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIStudio",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "AIStudio", targets: ["AIStudio"])],
    targets: [
        .executableTarget(
            name: "AIStudio",
            path: "Sources/AIStudio",
            swiftSettings: [.unsafeFlags(["-parse-as-library"])]
        )
    ]
)
