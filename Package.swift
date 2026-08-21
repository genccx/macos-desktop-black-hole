// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BlackHole",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BlackHole", targets: ["BlackHole"])
    ],
    targets: [
        .executableTarget(
            name: "BlackHole",
            path: "Sources/BlackHole"
        )
    ],
    swiftLanguageModes: [.v5]
)
