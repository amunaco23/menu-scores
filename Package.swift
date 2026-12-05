// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MenuScores",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MenuScoresCore", targets: ["MenuScoresCore"]),
        .executable(name: "MenuScores", targets: ["MenuScores"]),
        .executable(name: "MenuScoresDiagnostic", targets: ["MenuScoresDiagnostic"])
    ],
    targets: [
        .target(name: "MenuScoresCore"),
        .executableTarget(name: "MenuScores", dependencies: ["MenuScoresCore"]),
        .executableTarget(name: "MenuScoresDiagnostic", dependencies: ["MenuScoresCore"])
    ]
)
