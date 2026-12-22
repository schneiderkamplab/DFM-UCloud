// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AppleTransport",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [.library(name: "AppleTransport", targets: ["AppleTransport"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", exact: "0.15.5"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.90.0")
    ],
    targets: [
        .target(name: "AppleTransport", dependencies: [
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "NIOCore", package: "swift-nio")
        ]),
        .testTarget(name: "AppleTransportTests", dependencies: ["AppleTransport"])
    ],
    swiftLanguageModes: [.v5]
)
