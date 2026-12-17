// swift-tools-version:5.9
// Matrix Rust SDK (FFI für Swift) mit macOS-Slice für Entelli. Aufbau wie
// element-hq/matrix-rust-components-swift, damit `import MatrixRustSDK` unverändert bleibt.
// version, checksum und assetId setzt scripts/baue-matrix-sdk.sh --veroeffentlichen.
import PackageDescription

let version = "26.12.17-entelli.1"
let checksum = "02b3339fbecc6f96996724131d3d1808d9487f84626e6662a014d7372de1ae59"
let sdkCommit = "997dd25af8db25ae7464a55f9bef20052bfb8185"
// Das Repo ist privat: SwiftPM lädt Release-Anhänge nur über die API-Adresse (mit ~/.netrc für
// api.github.com, siehe README), nicht über github.com/…/releases/download.
let assetId = "898069916"
let url = "https://api.github.com/repos/elviooo/entelli-matrix-sdk/releases/assets/\(assetId).zip"

let package = Package(
    name: "MatrixRustSDK",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MatrixRustSDK", type: .dynamic, targets: ["MatrixRustSDK"]),
    ],
    targets: [
        .binaryTarget(name: "MatrixSDKFFI", url: url, checksum: checksum),
        .target(name: "MatrixRustSDK", dependencies: [.target(name: "MatrixSDKFFI")]),
    ]
)
