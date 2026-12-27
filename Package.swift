// swift-tools-version: 5.9
import PackageDescription
import Foundation

// libmpv link directory: Homebrew by default; override for cross-arch builds (e.g. x86_64).
let mpvLibDir = ProcessInfo.processInfo.environment["MACAST_MPV_LIBDIR"] ?? "/opt/homebrew/lib"

let package = Package(
    name: "MacastNext",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.1"),
        .package(path: "../MacPluginKit"),
    ],
    targets: [
        // libmpv C headers (client.h / render.h / render_gl.h) with custom module map.
        // Linked against Homebrew's libmpv (see MacastNext linkerSettings).
        .target(
            name: "CLibMPV",
            path: "Sources/CLibMPV",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "MacastNext",
            dependencies: ["CLibMPV", .product(name: "Sparkle", package: "Sparkle"), .product(name: "MacPluginKit", package: "MacPluginKit")],
            path: "Sources/MacastNext",
            swiftSettings: [
                // NSOpenGLView / OpenGL are deprecated since macOS 10.14 but still the API the
                // libmpv render context draws through → silence the 16 deprecation warnings.
                .unsafeFlags(["-Xcc", "-DGL_SILENCE_DEPRECATION"]),
            ],
            linkerSettings: [
                .unsafeFlags(["-L\(mpvLibDir)"]),
                .linkedLibrary("mpv"),
            ]
        )
    ]
)
