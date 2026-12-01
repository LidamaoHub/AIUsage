// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QuotaObserver",
    platforms: [.macOS("14.5")],
    products: [.executable(name: "QuotaObserver", targets: ["QuotaObserver"]),
               .executable(name: "QuotaAction", targets: ["QuotaAction"])],
    targets: [
        .target(name: "ProcessSupport"),
        .systemLibrary(name: "CSQLite"),
        .target(name: "QuotaCore", dependencies: ["ProcessSupport", "CSQLite"]),
        .executableTarget(name: "QuotaObserver", dependencies: ["QuotaCore"]),
        .executableTarget(name: "QuotaAction"),
        .testTarget(name: "QuotaCoreTests", dependencies: ["QuotaCore"])
    ]
)
