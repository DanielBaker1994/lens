// swift-tools-version: 6.2
import PackageDescription

// LensCore: pure logic (TOML, entities, actions, templates, hotkey specs), unit-tested.
// Lens: the AppKit agent app + CLI (probe, show, run).
// CLensHarper: C header for rust/lens-harper (harper-core); `make harper` builds liblens_harper.a, linked via -Xlinker.
let package = Package(
    name: "Lens",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "CLensHarper", path: "Sources/CLensHarper"),
        .target(
            name: "LensCore",
            dependencies: ["CLensHarper"],
            path: "Sources/LensCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "Lens",
            dependencies: ["LensCore"],
            path: "Sources/Lens",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "LensCoreTests",
            dependencies: ["LensCore"],
            path: "Tests/LensCoreTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
