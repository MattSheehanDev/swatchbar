// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Swatchbar",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "SwatchbarCore",
            path: "Sources/SwatchbarCore",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
            ]
        ),
        .executableTarget(
            name: "Swatchbar",
            dependencies: ["SwatchbarCore"],
            path: "Sources/Swatchbar",
            linkerSettings: [
                .linkedFramework("Carbon"),
            ]
        ),
        .testTarget(
            name: "SwatchbarCoreTests",
            dependencies: ["SwatchbarCore"],
            path: "Tests/SwatchbarCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
