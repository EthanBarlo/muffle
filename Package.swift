// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Muffle",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Muffle", targets: ["Muffle"]),
        .executable(name: "sonyctl", targets: ["sonyctl"]),
    ],
    targets: [
        // Protocol + Bluetooth + CoreAudio, no UI. Shared by the app and the CLI.
        .target(
            name: "HeadphonesCore",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreAudio"),
            ]
        ),
        .executableTarget(name: "sonyctl", dependencies: ["HeadphonesCore"]),
        .executableTarget(name: "Muffle", dependencies: ["HeadphonesCore"]),
        .testTarget(name: "HeadphonesCoreTests", dependencies: ["HeadphonesCore"]),
    ],
    swiftLanguageModes: [.v5]
)
