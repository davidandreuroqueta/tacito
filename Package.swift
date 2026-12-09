// swift-tools-version:5.9
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let strict: [SwiftSetting] = [.enableExperimentalFeature("StrictConcurrency")]

let package = Package(
    name: "Tacito",
    defaultLocalization: "en",
    platforms: [.macOS("14.4")],
    targets: [
        .target(
            name: "TacitoCore",
            path: "Sources/TacitoCore",
            resources: [.process("Resources")],
            swiftSettings: strict
        ),
        .target(
            name: "TacitoSystem",
            dependencies: ["TacitoCore"],
            path: "Sources/TacitoSystem",
            swiftSettings: strict
        ),
        .target(name: "ObjCExceptionCatcher", path: "Sources/ObjCExceptionCatcher"),
        .executableTarget(
            name: "Tacito",
            dependencies: ["TacitoCore", "TacitoSystem", "ObjCExceptionCatcher"],
            path: "Sources/Tacito",
            swiftSettings: strict,
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                    "-Xlinker", root + "/Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(
            name: "TacitoCoreTests",
            dependencies: ["TacitoCore"],
            path: "Tests/TacitoCoreTests"
        ),
        .testTarget(
            name: "TacitoSystemTests",
            dependencies: ["TacitoSystem", "TacitoCore"],
            path: "Tests/TacitoSystemTests"
        ),
    ]
)
