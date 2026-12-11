// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TableBookModules",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "Network", targets: ["Network"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-http-types", exact: "1.8.0"),
        .package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.10.3"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", exact: "1.8.2"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", exact: "1.1.0")
    ],
    targets: [
        .target(name: "Domain"),
        .target(
            name: "Network",
            dependencies: [
                "Domain",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession")
            ],
            plugins: [.plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator")]
        ),
        .target(name: "DesignSystem", resources: [.copy("Fonts")]),
        .testTarget(name: "NetworkTests", dependencies: ["Domain", "Network"])
    ]
)
