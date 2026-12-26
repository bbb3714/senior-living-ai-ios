// swift-tools-version: 5.9
import PackageDescription

// Pinned binary release from stasel/WebRTC. SwiftPM validates the SHA-256.
let package = Package(
    name: "WebRTC",
    platforms: [.iOS(.v16)],
    products: [.library(name: "WebRTC", targets: ["WebRTC"])],
    targets: [.binaryTarget(name: "WebRTC",
        url: "https://github.com/stasel/WebRTC/releases/download/154.0.0/WebRTC-M154.xcframework.zip",
        checksum: "a2bcdda93578c82452ceb6e49d54a2746e1bcb4caf7c2fa601ffac8028b58c16")]
)
