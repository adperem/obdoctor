// swift-tools-version: 6.2
import PackageDescription

// Núcleo OBD-II de Obdoctor: comandos y lista blanca, respuestas del ELM327, tramas ISO 15765-4 y
// clásicas, PID según SAE J1979, códigos de avería y VIN.
// Sin UIKit, SwiftUI ni Core Bluetooth para que se pruebe con `swift test` sin simulador.
// Sin dependencias externas.
let package = Package(
    name: "ObdNucleo",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "ObdNucleo", targets: ["ObdNucleo"]),
    ],
    targets: [
        .target(
            name: "ObdNucleo",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "ObdNucleoTests",
            dependencies: ["ObdNucleo"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
