// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Notchbeacon",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Notchbeacon",
            path: "Sources/Notchbeacon",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
