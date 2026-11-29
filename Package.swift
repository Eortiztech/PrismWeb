// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrismWeb",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "PrismWeb", targets: ["AppUI"]),
        .library(name: "AppEngine", targets: ["AppEngine"]),
        .library(name: "ComputeMetal", targets: ["ComputeMetal"]),
        .library(name: "CoreC", targets: ["CoreC"]),
    ],
    dependencies: [],
    targets: [
        // Layer 1A: Pure ISO C17 deterministic core (zero Foundation/ObjC/Swift deps)
        .target(
            name: "CoreC",
            dependencies: [],
            path: "Sources/CoreC",
            publicHeadersPath: "include",
            cSettings: [
                .define("__STDC_WANT_LIB_EXT1__", to: "1"),
            ]
        ),

        // Layer 1B: Metal 4 shaders, VideoPresenter & DevToolsOverlayRenderer
        .target(
            name: "ComputeMetal",
            dependencies: [],
            path: "Sources/ComputeMetal",
            resources: [
                .copy("kernels.metal"),
                .copy("include"),
            ]
        ),

        // Layer 2: Swift 6.2 strict-concurrency WebKit, Relay, Media, History, Bookmarks & DevTools
        .target(
            name: "AppEngine",
            dependencies: [
                "CoreC",
                "ComputeMetal",
            ],
            path: "Sources/AppEngine"
        ),

        // Layer 3: Pure native macOS SwiftUI + AppKit HIG UI (no WebKit, no CoreC, no ComputeMetal)
        .executableTarget(
            name: "AppUI",
            dependencies: [
                "AppEngine",
            ],
            path: "Sources/AppUI"
        ),

        // Deterministic Unit & Sanitizer Test Suite
        .testTarget(
            name: "CoreCTests",
            dependencies: [
                "CoreC",
                "ComputeMetal",
                "AppEngine",
            ],
            path: "Tests/CoreCTests"
        ),
    ],
    cLanguageStandard: .c17
)
