// swift-tools-version: 6.3

import PackageDescription

// Google Mobile Ads is an iOS binary. Core tests and the TLA+ model run on Linux
// with the SDK omitted:
//   SWIFT_ADMOB_KIT_GOOGLE=0 swift test
// Leave the variable unset (or set it to anything other than "0") so app builds
// still see the AdMobKit product and link the SDK only when that product is used.
let includeGoogleAds = Context.environment["SWIFT_ADMOB_KIT_GOOGLE"] != "0"

var products: [Product] = [
    .library(name: "AdMobKitCore", targets: ["AdMobKitCore"]),
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "AdMobKitCore"),
    .testTarget(
        name: "AdMobKitCoreTests",
        dependencies: ["AdMobKitCore"],
    ),
]

if includeGoogleAds {
    products.append(.library(name: "AdMobKit", targets: ["AdMobKit"]))
    dependencies.append(
        .package(
            url: "https://github.com/googleads/swift-package-manager-google-mobile-ads.git",
            from: "13.6.0",
        ),
    )
    targets.append(contentsOf: [
        .target(
            name: "AdMobKit",
            dependencies: [
                "AdMobKitCore",
                .product(
                    name: "GoogleMobileAds",
                    package: "swift-package-manager-google-mobile-ads",
                ),
            ],
        ),
        .testTarget(
            name: "AdMobKitTests",
            dependencies: ["AdMobKit"],
        ),
    ])
}

let package = Package(
    name: "SwiftAdMobKit",
    platforms: [
        .iOS(.v26),
    ],
    products: products,
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6],
)
