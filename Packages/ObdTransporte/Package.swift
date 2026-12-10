// swift-tools-version: 6.2
import PackageDescription

// Transportes de Obdoctor hacia el adaptador ELM327: Bluetooth LE (Core Bluetooth) y, más adelante, Wi-Fi.
// La lógica que no depende del sistema (acumulador de respuestas, troceado, perfiles de adaptador y
// el canal serie con una sola petición en vuelo) se prueba con `swift test` sin simulador ni adaptador.
// Sin dependencias externas: solo el paquete local ObdNucleo.
let package = Package(
    name: "ObdTransporte",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "ObdTransporte", targets: ["ObdTransporte"]),
    ],
    dependencies: [
        .package(path: "../ObdNucleo"),
    ],
    targets: [
        .target(
            name: "ObdTransporte",
            dependencies: [
                .product(name: "ObdNucleo", package: "ObdNucleo"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "ObdTransporteTests",
            dependencies: [
                "ObdTransporte",
                .product(name: "ObdNucleo", package: "ObdNucleo"),
                .product(name: "SimuladorELM", package: "ObdNucleo"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
