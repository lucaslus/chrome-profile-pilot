// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChromeProfilePilot",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "ChromeProfilePilot", targets: ["ProfileHop"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .target(name: "ProfileCore", resources: [.process("Resources")]),
        .executableTarget(name: "ProfileHop", dependencies: ["ProfileCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("Carbon"),
                             .linkedFramework("ApplicationServices"), .linkedFramework("ServiceManagement")]),
        .testTarget(name: "ProfileCoreTests", dependencies: ["ProfileCore"]),
        .testTarget(name: "ProfileHopTests", dependencies: ["ProfileHop"])
    ],
    swiftLanguageModes: [.v5]
)
