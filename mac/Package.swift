// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TVCast",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TVCastApp", targets: ["TVCastApp"]),
    ],
    dependencies: [],
    targets: [
        // Domain layer
        .target(
            name: "CastDomain",
            dependencies: [],
            path: "Sources/CastDomain"
        ),

        // Protocol layer
        .target(
            name: "CastProtocol",
            dependencies: [],
            path: "Sources/CastProtocol"
        ),

        // Infrastructure layer
        .target(
            name: "CastInfrastructure",
            dependencies: [
                "CastDomain",
                "CastProtocol",
            ],
            path: "Sources/CastInfrastructure"
        ),

        // Presentation layer
        .target(
            name: "CastPresentation",
            dependencies: [
                "CastDomain",
            ],
            path: "Sources/CastPresentation"
        ),

        // App (executable)
        .executableTarget(
            name: "TVCastApp",
            dependencies: [
                "CastDomain",
                "CastProtocol",
                "CastInfrastructure",
                "CastPresentation",
            ],
            path: "Sources/TVCastApp"
        ),

        // Test support
        .target(
            name: "TestSupport",
            dependencies: [
                "CastDomain",
                "CastProtocol",
            ],
            path: "Tests/TestSupport"
        ),

        // Test targets
        .testTarget(
            name: "TestSupportTests",
            dependencies: [
                "TestSupport",
            ],
            path: "Tests/TestSupportTests",
            resources: [
                .copy("Fixtures"),
            ]
        ),

        .testTarget(
            name: "CastDomainTests",
            dependencies: [
                "CastDomain",
                "TestSupport",
            ],
            path: "Tests/CastDomainTests"
        ),

        .testTarget(
            name: "CastProtocolTests",
            dependencies: [
                "CastProtocol",
                "TestSupport",
            ],
            path: "Tests/CastProtocolTests"
        ),

        .testTarget(
            name: "CastInfrastructureTests",
            dependencies: [
                "CastInfrastructure",
                "TestSupport",
            ],
            path: "Tests/CastInfrastructureTests"
        ),

        // Measurements on the real hardware encoder; they report rather than gate, so they
        // only run under `make measure-mac`.
        .testTarget(
            name: "CastMeasurementTests",
            dependencies: [
                "CastDomain",
                "CastInfrastructure",
            ],
            path: "Tests/CastMeasurementTests"
        ),

        // Real Mac adapters against tv/receiver-cli; only runs under `make interop`.
        .testTarget(
            name: "CastInteropTests",
            dependencies: [
                "CastDomain",
                "CastProtocol",
                "CastInfrastructure",
                "TestSupport",
            ],
            path: "Tests/CastInteropTests"
        ),

        .testTarget(
            name: "CastPresentationTests",
            dependencies: [
                "CastPresentation",
                "CastDomain",
                "TestSupport",
            ],
            path: "Tests/CastPresentationTests"
        ),
    ]
)
