// swift-tools-version: 5.9
// Pure rules without any Apple framework. `swift test` works on Mac, Windows and Linux, so nobody needs the Mac for this part.
// The app target uses the SAME files (add Sources/SummitRules to it as a folder). That is why nothing here is `public`.
import PackageDescription
let package = Package(name: "SummitRules", targets: [
    .target(name: "SummitRules"),
    .testTarget(name: "SummitRulesTests", dependencies: ["SummitRules"], resources: [.copy("vectors")]),
])
