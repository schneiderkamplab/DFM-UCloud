// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AppleTransport",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [.library(name: "AppleTransport", targets: ["AppleTransport"])],
    dependencies: [
        .package(path: "Vendor/swift-nio-ssh"),
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.7.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.90.0")
    ],
    targets: [
        .target(name: "AppleTransport", dependencies: [
            .product(name: "BigInt", package: "BigInt"),
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "NIOCore", package: "swift-nio")
        ]),
        .testTarget(name: "AppleTransportTests", dependencies: ["AppleTransport"])
    ],
    swiftLanguageModes: [.v5]
)
