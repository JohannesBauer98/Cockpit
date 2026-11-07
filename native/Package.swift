// swift-tools-version: 6.1
import PackageDescription
import Foundation

func documentation(_ directories: [String] = []) -> [String] {
  let files = ["AGENTS.md", "README.md"]
  return files + directories.flatMap { directory in files.map { "\(directory)/\($0)" } }
}

// New work packages may carry their own short guide without changing this manifest.
func recursiveDocumentation(_ directory: String) -> [String] {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent(directory)
  let paths = FileManager.default.enumerator(atPath: root.path)?.allObjects as? [String] ?? []
  return paths.filter { ["AGENTS.md", "README.md"].contains(URL(fileURLWithPath: $0).lastPathComponent) }.sorted()
}

let featureRoot = "Sources/VermoegenApp/Features"
let sourceRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let featureNames = (try! FileManager.default.contentsOfDirectory(atPath: sourceRoot.appendingPathComponent(featureRoot).path))
  .filter { name in
    let directory = sourceRoot.appendingPathComponent(featureRoot).appendingPathComponent(name)
    return (FileManager.default.enumerator(atPath: directory.path)?.allObjects as? [String] ?? [])
      .contains { $0.hasSuffix(".swift") }
  }.sorted()
let sharedAppDependencies: [Target.Dependency] = [
  "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "AppContracts", "AppInterface",
]
let featureTargets: [Target] = featureNames.map { name in
  let path = "\(featureRoot)/\(name)"
  return .target(name: "Feature\(name)", dependencies: sharedAppDependencies + ["DesignSystem"],
                 path: path, exclude: recursiveDocumentation(path))
}
let featureDependencies: [Target.Dependency] = featureNames.map { .byName(name: "Feature\($0)") }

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
  targets: featureTargets + [
    .target(name: "AppInterface", dependencies: ["PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "AppContracts"], path: "Modules/App/AppInterface", exclude: recursiveDocumentation("Modules/App/AppInterface")),
    .target(name: "DesignSystem", dependencies: sharedAppDependencies, path: "Sources/VermoegenApp/DesignSystem", exclude: recursiveDocumentation("Sources/VermoegenApp/DesignSystem")),
    .target(name: "AppContracts", dependencies: ["PortfolioCore"], path: "Modules/App/AppContracts", exclude: documentation(), resources: [.process("Resources")]),
    .target(name: "ImportKit", dependencies: ["PortfolioCore"], path: "Modules/Importers/ImportKit", exclude: documentation()),
    .target(name: "PDFAdapters", dependencies: ["PortfolioCore", "ImportKit"], path: "Modules/Importers/PDF", exclude: recursiveDocumentation("Modules/Importers/PDF")),
    .target(name: "ReferenceCases", path: "Support/ReferenceCases", exclude: documentation()),
    .systemLibrary(name: "CSQLite"),
    .target(name: "PortfolioCore", exclude: documentation()),
    .target(
      name: "PortfolioIO", dependencies: ["PortfolioCore", "ImportKit", "PDFAdapters"],
      exclude: documentation(["CSV", "Flex", "Import", "PDF", "XML"])),
    .target(
      name: "PortfolioPersistence", dependencies: ["PortfolioCore", "CSQLite"],
      exclude: documentation()),
    .target(name: "PortfolioMarketData", dependencies: ["PortfolioCore"], exclude: documentation()),
    .target(
      name: "VermoegenApp",
      dependencies: sharedAppDependencies + ["DesignSystem"] + featureDependencies,
      exclude: recursiveDocumentation("Sources/VermoegenApp") + ["Features", "DesignSystem"]),
    .executableTarget(
      name: "VermoegenLauncher", dependencies: ["VermoegenApp"], exclude: documentation()),
    .executableTarget(
      name: "PortfolioChecks",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "CSQLite", "ReferenceCases",
      ], path: "Checks", exclude: recursiveDocumentation("Checks")),
    .executableTarget(
      name: "PortfolioViewChecks",
      dependencies: ["VermoegenApp", "ReferenceCases", "DesignSystem"] + sharedAppDependencies + featureDependencies,
      path: "UITests", exclude: recursiveDocumentation("UITests") + ["check.py"]),
    .executableTarget(
      name: "PortfolioCLI",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData",
      ], path: "CLI", exclude: documentation()),
    .testTarget(name: "PortfolioCoreTests", dependencies: ["PortfolioCore"], exclude: documentation()),
  ]
)
