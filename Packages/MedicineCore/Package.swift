// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MedicineCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "MedicineCore", targets: ["MedicineCore"])],
    targets: [
        .target(name: "MedicineCore"),
        .testTarget(name: "MedicineCoreTests", dependencies: ["MedicineCore"], resources: [.copy("Fixtures")]),
    ]
)
