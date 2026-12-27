// swift-tools-version: 6.0
import PackageDescription

// Everything in the surf app that has a rule in it and no view: the feed and how it is decoded, which read
// wins, the crown and the swipe, what the watch face shows and for how long, the phone page's recovery, and
// the failure outbox. It imports nothing but Foundation and Combine, so `swift test` runs it on any Mac.
let package = Package(
    name: "SurfCore",
    platforms: [.iOS(.v17), .watchOS(.v11), .macOS(.v14)],
    products: [.library(name: "SurfCore", targets: ["SurfCore"])],
    targets: [
        .target(name: "SurfCore"),
        .testTarget(name: "SurfCoreTests", dependencies: ["SurfCore"], resources: [.copy("live.json")]),
    ]
)
