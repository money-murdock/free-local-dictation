// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "PersonalDictation",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PersonalDictation", targets: ["PersonalDictation"])],
    targets: [
        .target(name: "DictationCore"),
        .executableTarget(name: "PersonalDictation", dependencies: ["DictationCore"]),
        .executableTarget(name: "PolicyChecks", dependencies: ["DictationCore"], path: "Tests/DictationCoreTests")
    ],
    swiftLanguageModes: [.v5]
)
