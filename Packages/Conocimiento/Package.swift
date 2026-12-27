// swift-tools-version: 6.2
import PackageDescription

// Conocimiento de Obdoctor: códigos de avería de OBDex (CC0-1.0, importados de un commit fijo con
// scripts/importar_obdex.py) y fichas propias en español (ADR-0024). Las reglas de la ITV salen del RD 920/2017.
// La gravedad y el "¿puedo conducir?" salen solo de fichas revisadas, nunca del modelo de IA.
// Sin dependencias externas.
let package = Package(
    name: "Conocimiento",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "Conocimiento", targets: ["Conocimiento"]),
    ],
    dependencies: [
        .package(path: "../ObdNucleo"),
    ],
    targets: [
        .target(
            name: "Conocimiento",
            dependencies: [
                .product(name: "ObdNucleo", package: "ObdNucleo"),
            ],
            resources: [
                .copy("Recursos/itv-es.json"),
                .copy("Recursos/obdex.json"),
                .copy("Recursos/fichas-es.json"),
                .copy("Recursos/titulos-es.json"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "ConocimientoTests",
            dependencies: [
                "Conocimiento",
                .product(name: "ObdNucleo", package: "ObdNucleo"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
