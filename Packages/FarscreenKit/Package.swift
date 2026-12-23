// swift-tools-version: 6.0
// FarscreenKit: Farscreen's engine. No interface code lives here.
//
// - FarscreenCore: the library of computers, Keychain credentials, known server identities,
//   the key-mapping layer, the shared framebuffer and the RemoteSession protocol.
// - FarscreenVNC: Farscreen's own RFB (VNC) client, including Apple Remote Desktop sign-in.
// - FarscreenRDP: RDP through FreeRDP (Apache 2.0), via a small C bridge.
import PackageDescription

let package = Package(
    name: "FarscreenKit",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "FarscreenCore", targets: ["FarscreenCore"]),
        .library(name: "FarscreenVNC", targets: ["FarscreenVNC"]),
        .library(name: "FarscreenRDP", targets: ["FarscreenRDP"]),
    ],
    targets: [
        .target(name: "FarscreenCore"),
        .target(name: "FarscreenVNC", dependencies: ["FarscreenCore"]),
        .binaryTarget(name: "FreeRDP", path: "Vendor/FreeRDP.xcframework"),
        .target(
            name: "CFreeRDPBridge",
            dependencies: ["FreeRDP"],
            cSettings: [.unsafeFlags(["-Wno-deprecated-declarations"])],
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedLibrary("z"),
                .linkedLibrary("iconv"),
            ]
        ),
        .target(name: "FarscreenRDP", dependencies: ["FarscreenCore", "CFreeRDPBridge"]),
        .testTarget(name: "FarscreenCoreTests", dependencies: ["FarscreenCore"]),
        .testTarget(name: "FarscreenVNCTests", dependencies: ["FarscreenVNC", "FarscreenCore"]),
        .testTarget(name: "FarscreenRDPTests", dependencies: ["FarscreenRDP", "FarscreenCore"]),
    ]
)
