// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "wechat-favorites-mac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "wxlinks", targets: ["wxlinks"])],
    targets: [
        .target(name: "LinkShelf"),
        .executableTarget(name: "wxlinks", dependencies: ["LinkShelf"]),
        .testTarget(name: "LinkShelfTests", dependencies: ["LinkShelf"]),
    ]
)
