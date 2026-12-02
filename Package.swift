// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EyeRest",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "EyeRest",
            path: "Sources/EyeRest",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
