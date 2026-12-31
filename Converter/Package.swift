// swift-tools-version: 6.1
// Local wrapper: XcodeGen cannot switch on a package trait, and the neural converter (Zenzai) is behind one.
import PackageDescription

let package = Package(
    name: "Converter",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "Converter", targets: ["Converter"])],
    dependencies: [
        .package(url: "https://github.com/azooKey/AzooKeyKanaKanjiConverter", exact: "0.11.2", traits: ["ZenzaiCPU"])
    ],
    targets: [
        .target(
            name: "Converter",
            dependencies: [.product(name: "KanaKanjiConverterModuleWithDefaultDictionary", package: "AzooKeyKanaKanjiConverter")],
            swiftSettings: [.interoperabilityMode(.Cxx)]
        ),
        .executableTarget(name: "NameDictionary", dependencies: ["Converter"], swiftSettings: [.interoperabilityMode(.Cxx)]),
        .executableTarget(name: "Bench", dependencies: ["Converter"], swiftSettings: [.interoperabilityMode(.Cxx)]),
        .executableTarget(name: "NeuralCheck", dependencies: ["Converter"], swiftSettings: [.interoperabilityMode(.Cxx)]),
    ]
)
