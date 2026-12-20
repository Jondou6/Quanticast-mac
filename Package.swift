// swift-tools-version:5.9
import PackageDescription

var products: [Product] = []
var targets: [Target] = [
    .target(name: "CCore", cxxSettings: [.unsafeFlags(["-O2"])]),
    .target(name: "QuantiCore", dependencies: ["CCore"]),
    .executableTarget(name: "coretest", dependencies: ["QuantiCore"]),
]
#if os(macOS)
products += [.executable(name: "QuantiCast", targets: ["QuantiCast"]), .library(name: "QuantiCore", targets: ["QuantiCore"]), .library(name: "QuantiMarkup", targets: ["QuantiMarkup"]), .library(name: "QuantiPhone", targets: ["QuantiPhone"])]
targets.append(.target(name: "QuantiMarkup", dependencies: ["QuantiCore"]))
targets.append(.target(name: "QuantiPhone", dependencies: ["QuantiCore"]))
targets.append(.executableTarget(name: "mactest", dependencies: ["QuantiMarkup", "QuantiPhone"]))
targets.append(.executableTarget(name: "QuantiCast", dependencies: ["QuantiCore", "QuantiMarkup"], linkerSettings: [.linkedFramework("AVKit")])) // Trim's VideoPlayer needs AVPlayerView from AVKit
#endif

let package = Package(name: "QuantiCast", platforms: [.macOS(.v14), .iOS(.v17)], products: products, targets: targets, cxxLanguageStandard: .cxx17)
