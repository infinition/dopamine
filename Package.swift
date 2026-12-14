// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Dopamine",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Dopamine", targets: ["Dopamine"])
    ],
    targets: [
        .executableTarget(
            name: "Dopamine",
            path: "Sources/Dopamine",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("EventKit"),
                .linkedFramework("Speech"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "DopamineTests",
            dependencies: ["Dopamine"],
            path: "Tests/DopamineTests"
        )
    ]
)
