// swift-tools-version: 6.2
import PackageDescription

// Los informes de Obdoctor: las señales de un coche usado a partir de la lectura, los datos de la
// documentación y la revisión visual. El PDF lo dibuja la app. Sin UIKit y sin dependencias externas.
let package = Package(
    name: "Informes",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "Informes", targets: ["Informes"]),
    ],
    dependencies: [
        .package(path: "../ObdNucleo"),
        .package(path: "../Conocimiento"),
    ],
    targets: [
        .target(
            name: "Informes",
            dependencies: [
                .product(name: "ObdNucleo", package: "ObdNucleo"),
                .product(name: "Conocimiento", package: "Conocimiento"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "InformesTests",
            dependencies: [
                "Informes",
                .product(name: "ObdNucleo", package: "ObdNucleo"),
                .product(name: "Conocimiento", package: "Conocimiento"),
                .product(name: "SimuladorELM", package: "ObdNucleo"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
