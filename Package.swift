// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacastNext",
    platforms: [.macOS(.v14)],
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
            dependencies: ["CLibMPV"],
            path: "Sources/MacastNext",
            linkerSettings: [
                .unsafeFlags(["-L/opt/homebrew/lib"]),
                .linkedLibrary("mpv"),
            ]
        )
    ]
)
