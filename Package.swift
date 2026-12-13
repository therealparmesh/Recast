// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Recast",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", from: "2.10.1")
    ],
    targets: [
        .executableTarget(
            name: "Recast",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            exclude: ["Info.plist"],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(name: "RecastTests", dependencies: ["Recast"])
    ]
)
