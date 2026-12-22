// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SnapFlow",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SnapFlow",
            path: "Sources/SnapFlow",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreImage"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("PDFKit")
            ]
        )
    ]
)
