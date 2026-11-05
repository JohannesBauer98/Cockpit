// swift-tools-version: 6.1
import PackageDescription

let package = Package(
  name: "Vermoegen",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "Vermoegen", targets: ["VermoegenApp"]),
    .executable(name: "PortfolioChecks", targets: ["PortfolioChecks"]),
    .executable(name: "PortfolioCLI", targets: ["PortfolioCLI"]),
    .library(name: "PortfolioCore", targets: ["PortfolioCore"]),
    .library(name: "PortfolioIO", targets: ["PortfolioIO"]),
    .library(name: "PortfolioPersistence", targets: ["PortfolioPersistence"]),
  ],
  targets: [
    .systemLibrary(name: "CSQLite"),
    .target(name: "PortfolioCore"),
    .target(name: "PortfolioIO", dependencies: ["PortfolioCore"]),
    .target(name: "PortfolioPersistence", dependencies: ["PortfolioCore", "CSQLite"]),
    .target(name: "PortfolioMarketData", dependencies: ["PortfolioCore"]),
    .executableTarget(
      name: "VermoegenApp",
      dependencies: ["PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData"]),
    .executableTarget(
      name: "PortfolioChecks",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "CSQLite",
      ], path: "Checks"),
    .executableTarget(
      name: "PortfolioCLI",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData",
      ], path: "CLI"),
    .testTarget(name: "PortfolioCoreTests", dependencies: ["PortfolioCore"]),
    .testTarget(name: "PortfolioIOTests", dependencies: ["PortfolioCore", "PortfolioIO"]),
    .testTarget(
      name: "PortfolioPersistenceTests", dependencies: ["PortfolioCore", "PortfolioPersistence"]),
  ]
)
