// swift-tools-version:5.9
import PackageDescription

var products: [Product] = []
var targets: [Target] = [
    .target(name: "CCore", cxxSettings: [.unsafeFlags(["-O2"])]),
    .target(name: "QuantiCore", dependencies: ["CCore"]),
    .executableTarget(name: "coretest", dependencies: ["QuantiCore"]),
]
#if os(macOS)
products.append(.executable(name: "QuantiCast", targets: ["QuantiCast"]))
targets.append(.target(name: "QuantiMarkup", dependencies: ["QuantiCore"]))
targets.append(.executableTarget(name: "mactest", dependencies: ["QuantiMarkup"]))
targets.append(.executableTarget(name: "QuantiCast", dependencies: ["QuantiCore", "QuantiMarkup"]))
#endif

let package = Package(name: "QuantiCast", platforms: [.macOS(.v14)], products: products, targets: targets, cxxLanguageStandard: .cxx17)
