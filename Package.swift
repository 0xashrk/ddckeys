// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ddckeys",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DDCKit", targets: ["DDCKit"]),
        .executable(name: "ddckeys", targets: ["ddckeys"]),
        .executable(name: "DDCKeysApp", targets: ["DDCKeysApp"]),
    ],
    targets: [
        .target(
            name: "DDCKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreGraphics")]
        ),
        .target(name: "DDCKeysCore", dependencies: ["DDCKit"]),
        .executableTarget(name: "ddckeys", dependencies: ["DDCKit", "DDCKeysCore"]),
        .executableTarget(
            name: "DDCKeysApp",
            dependencies: ["DDCKit", "DDCKeysCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "DDCKitTests", dependencies: ["DDCKit"]),
        .testTarget(name: "DDCKeysCoreTests", dependencies: ["DDCKeysCore"]),
    ]
)
