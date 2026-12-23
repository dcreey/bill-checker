// swift-tools-version: 5.9
// BillCore: everything Bill Checker does that isn't a screen. Reading the bill (Vision OCR, PDFKit), finding the lines,
// explaining codes, the checks, the price comparison with Medical Cost Map, and the letters. No outside dependencies.
import PackageDescription

let package = Package(
    name: "BillCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BillCore", targets: ["BillCore"])],
    targets: [
        .target(name: "BillCore", resources: [.process("Resources")]),
        .testTarget(name: "BillCoreTests", dependencies: ["BillCore"])
    ]
)
