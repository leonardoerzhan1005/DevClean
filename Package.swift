// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DevClean",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DevClean",
            path: "Sources/DevClean"
        ),
        .testTarget(
            name: "DevCleanTests",
            dependencies: ["DevClean"],
            path: "Tests/DevCleanTests"
        )
    ]
)
