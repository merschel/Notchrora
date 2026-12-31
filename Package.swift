// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Notchrora",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Notchrora",
            path: "Sources/Notchrora",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
