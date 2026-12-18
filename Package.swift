// swift-tools-version:5.9
//
// The analysis core (BodyLanguage/Core) is plain Foundation code. The iPhone
// app compiles those files directly as part of the app target; this package
// exists only so the same files can be unit-tested with `swift test`,
// including on Linux where Vision and SwiftUI are unavailable.
import PackageDescription

let package = Package(
    name: "BodyLanguageCore",
    targets: [
        .target(name: "BodyLanguageCore", path: "BodyLanguage/Core"),
        .testTarget(name: "BodyLanguageCoreTests",
                    dependencies: ["BodyLanguageCore"],
                    path: "Tests/BodyLanguageCoreTests"),
    ]
)
