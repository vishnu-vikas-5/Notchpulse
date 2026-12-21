// swift-tools-version:5.9
// Notchpulse: a native macOS app that lives in the notch.
//
// Build a runnable, signed app bundle with `./scripts/build-app.sh`.
// `swift run` also works for quick UI checks, but notifications, EventKit,
// launch at login and Automation prompts need the real bundle (Info.plist).
import PackageDescription

let package = Package(
    name: "Notchpulse",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Notchpulse", targets: ["Notchpulse"]),
    ],
    targets: [
        // Pure logic with no AppKit dependency, so it can be unit tested.
        .target(
            name: "NotchpulseCore",
            path: "Sources/NotchpulseCore"
        ),
        .executableTarget(
            name: "Notchpulse",
            dependencies: ["NotchpulseCore"],
            path: "Sources/Notchpulse",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Carbon"),
            ]
        ),
        .testTarget(
            name: "NotchpulseCoreTests",
            dependencies: ["NotchpulseCore"],
            path: "Tests/NotchpulseCoreTests"
        ),
    ]
)
