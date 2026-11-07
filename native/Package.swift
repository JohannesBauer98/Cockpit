// swift-tools-version: 6.1
import PackageDescription

func documentation(_ directories: [String] = []) -> [String] {
  let files = ["AGENTS.md", "README.md"]
  return files + directories.flatMap { directory in files.map { "\(directory)/\($0)" } }
}

let package = Package(
  name: "Vermoegen",
  defaultLocalization: "en",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "Vermoegen", targets: ["VermoegenLauncher"]),
    .executable(name: "PortfolioChecks", targets: ["PortfolioChecks"]),
    .executable(name: "PortfolioViewChecks", targets: ["PortfolioViewChecks"]),
    .executable(name: "PortfolioCLI", targets: ["PortfolioCLI"]),
    .library(name: "PortfolioCore", targets: ["PortfolioCore"]),
    .library(name: "PortfolioIO", targets: ["PortfolioIO"]),
    .library(name: "PortfolioPersistence", targets: ["PortfolioPersistence"]),
  ],
  targets: [
    .target(name: "ReferenceCases", path: "Support/ReferenceCases", exclude: documentation()),
    .systemLibrary(name: "CSQLite"),
    .target(name: "PortfolioCore", exclude: documentation()),
    .target(
      name: "PortfolioIO", dependencies: ["PortfolioCore"],
      exclude: documentation(["CSV", "Flex", "Import", "PDF", "XML"])),
    .target(
      name: "PortfolioPersistence", dependencies: ["PortfolioCore", "CSQLite"],
      exclude: documentation()),
    .target(name: "PortfolioMarketData", dependencies: ["PortfolioCore"], exclude: documentation()),
    .target(
      name: "VermoegenApp",
      dependencies: ["PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData"],
      exclude: documentation(["Session", "Views"]),
      resources: [.process("Resources")]),
    .executableTarget(
      name: "VermoegenLauncher", dependencies: ["VermoegenApp"], exclude: documentation()),
    .executableTarget(
      name: "PortfolioChecks",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "CSQLite", "ReferenceCases",
      ], path: "Checks", exclude: documentation(["Core", "IO", "IO/PDF", "MarketData", "Persistence"])),
    .executableTarget(
      name: "PortfolioViewChecks",
      dependencies: ["VermoegenApp", "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "ReferenceCases"],
      path: "UITests", exclude: documentation() + ["check.py"]),
    .executableTarget(
      name: "PortfolioCLI",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData",
      ], path: "CLI", exclude: documentation()),
    .testTarget(name: "PortfolioCoreTests", dependencies: ["PortfolioCore"], exclude: documentation()),
  ]
)
