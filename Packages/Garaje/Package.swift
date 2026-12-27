// swift-tools-version: 6.2
import PackageDescription

// El garaje de Obdoctor: coches, historial de lecturas, recordatorios, plan de avisos y su guardado en un
// archivo con protección de datos (ADR-0030). Sin UIKit ni SwiftUI y sin dependencias externas.
let package = Package(
    name: "Garaje",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "Garaje", targets: ["Garaje"]),
    ],
    dependencies: [
        .package(path: "../ObdNucleo"),
        .package(path: "../Conocimiento"),
    ],
    targets: [
        .target(
            name: "Garaje",
            dependencies: [
                .product(name: "ObdNucleo", package: "ObdNucleo"),
                .product(name: "Conocimiento", package: "Conocimiento"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "GarajeTests",
            dependencies: [
                "Garaje",
                .product(name: "ObdNucleo", package: "ObdNucleo"),
                .product(name: "Conocimiento", package: "Conocimiento"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
