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

let featureRoot = "src/macOS/CockpitApp/Features"
let portfolioRoot = "src/Shared/Portfolio"
let phoneUIRoot = "src/iOS/CockpitPhoneUI"
let sourceRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let featureNames = (try! FileManager.default.contentsOfDirectory(atPath: sourceRoot.appendingPathComponent(featureRoot).path))
  .filter { name in
    let directory = sourceRoot.appendingPathComponent(featureRoot).appendingPathComponent(name)
    return (FileManager.default.enumerator(atPath: directory.path)?.allObjects as? [String] ?? [])
      .contains { $0.hasSuffix(".swift") }
  }.sorted()
let macAppDependencies: [Target.Dependency] = [
  "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "AppContracts", "AppInterface",
]
struct FeatureConfiguration {
  let target: String
  let dependencies: [Target.Dependency]
  init(_ target: String, _ dependencies: [Target.Dependency]) {
    self.target = target
    self.dependencies = dependencies
  }
}

let portableStores: [String: FeatureConfiguration] = [
  "Analysis": FeatureConfiguration("AnalysisState", ["AppContracts", "AppPresentation", "PortfolioCore"]),
  "Bookings": FeatureConfiguration("BookingsState", ["AppContracts", "PortfolioCore"]),
  "Imports": FeatureConfiguration("ImportsState", ["AppContracts", "PortfolioCore", "PortfolioIO"]),
  "MarketData": FeatureConfiguration("MarketDataState", ["AppContracts", "AppPresentation", "PortfolioCore", "PortfolioMarketData", "PortfolioIO"]),
  "Payments": FeatureConfiguration("PaymentsState", ["AppContracts", "AppPresentation", "PortfolioCore"]),
  "Planning": FeatureConfiguration("PlanningState", ["AppContracts", "AppPresentation", "PortfolioCore"]),
]
let portableStoreTargets = portableStores.keys.sorted().map { name -> Target in
  let store = portableStores[name]!
  let path = "src/Shared/App/FeatureState/\(name)"
  return .target(name: store.target, dependencies: store.dependencies, path: path,
                 exclude: recursiveDocumentation(path))
}
let portableStoreDependencies: [Target.Dependency] =
  portableStores.keys.sorted().map { .byName(name: portableStores[$0]!.target) }
// Every feature opts into specific dependencies. No implicit bridge or portable store.
let desktopFeatureDependencies: [String: [Target.Dependency]] = [
  "Accounts": ["AppContracts", "AppInterface", "DesktopComponents", "PortfolioCore", "PortfolioIO", "PortfolioMarketData"],
  "Allocation": ["AppContracts", "AppInterface", "DesktopComponents", "PortfolioCore"],
  "Analysis": ["AnalysisState", "AppContracts", "AppPresentation", "DesignSystem", "DesktopPortfolioControls", "PortfolioCore"],
  "Bookings": ["AppContracts", "AppInterface", "BookingsState", "DesignSystem", "DesktopComponents", "PortfolioCore"],
  "Currencies": ["AppContracts", "DesignSystem", "PortfolioCore"],
  "Dashboards": ["AppContracts", "AppInterface", "DesktopComponents", "PortfolioCore", "PortfolioIO"],
  "Imports": ["AppContracts", "AppInterface", "AppPresentation", "AppSession", "DesktopComponents", "ImportsState", "PortfolioCore", "PortfolioIO"],
  "Payments": ["AnalysisState", "AppContracts", "AppPresentation", "DesignSystem", "DesktopPortfolioControls", "PaymentsState", "PortfolioCore"],
  "Planning": ["AnalysisState", "AppContracts", "AppPresentation", "DesignSystem", "DesktopPortfolioControls", "MarketDataState", "PlanningState", "PortfolioCore"],
  "Securities": ["AppContracts", "AppInterface", "DesktopComponents", "PortfolioCore", "PortfolioMarketData"],
  "Settings": ["AppContracts", "AppInterface", "DesktopComponents", "PortfolioMarketData"],
  "Walkthrough": ["AppContracts", "DesktopComponents"],
]
let featureTargets: [Target] = featureNames.map { name in
  let path = "\(featureRoot)/\(name)"
  guard let dependencies = desktopFeatureDependencies[name] else {
    fatalError("Declare dependencies for \(name) in desktopFeatureDependencies")
  }
  return .target(
    name: "Feature\(name)", dependencies: dependencies,
    path: path, exclude: recursiveDocumentation(path))
}
let featureDependencies: [Target.Dependency] = featureNames.map { .byName(name: "Feature\($0)") }
// The view checks use @testable imports, which only compile in debug. tools/check-native.py --all-products
// sets this to build every optimized product in one SwiftPM run.
let optimizedProductsOnly = ProcessInfo.processInfo.environment["COCKPIT_OPTIMIZED_PRODUCTS"] == "1"
let viewCheckProducts: [Product] = optimizedProductsOnly ? [] : [
  .executable(name: "PortfolioViewChecks", targets: ["PortfolioViewChecks"]),
  .executable(name: "CockpitPhonePreview", targets: ["CockpitPhonePreview"]),
]
let viewCheckTargets: [Target] = optimizedProductsOnly ? [] : [
  // Build only the Mac verification products in one SwiftPM invocation. These
  // aggregation targets are never dependencies of a shipping app or library.
  .target(name: "MacAppBuild", dependencies: ["CockpitLauncher", "PortfolioViewChecks"],
          path: "tests/Support/BuildProducts/MacApp"),
  .target(name: "MacVerificationBuild", dependencies: ["MacAppBuild", "PortfolioChecks"],
          path: "tests/Support/BuildProducts/MacVerification"),
  .executableTarget(
    name: "CockpitPhonePreview", dependencies: ["CockpitPhoneUI"], path: "src/iOS/PreviewHost"),
  .executableTarget(
    name: "PortfolioViewChecks",
    dependencies: ["CockpitApp", "ReferenceCases", "DesignSystem", "DesktopComponents", "AppSession"] + macAppDependencies
      + featureDependencies + portableStoreDependencies,
    path: "tests/macOS/ViewChecks", exclude: recursiveDocumentation("tests/macOS/ViewChecks") + ["check.py"]),
]

let package = Package(
  name: "Cockpit",
  defaultLocalization: "en",
  platforms: [.macOS(.v14), .iOS(.v17)],
  products: [
    .executable(name: "Cockpit", targets: ["CockpitLauncher"]),
    .executable(name: "PortfolioChecks", targets: ["PortfolioChecks"]),
    .library(name: "PortfolioCore", targets: ["PortfolioCore"]),
    .library(name: "PortfolioIO", targets: ["PortfolioIO"]),
    .library(name: "PortfolioPersistence", targets: ["PortfolioPersistence"]),
    .library(name: "CockpitPhoneUI", targets: ["CockpitPhoneUI"]),
  ] + viewCheckProducts,
  targets: featureTargets + portableStoreTargets + viewCheckTargets + [
    .target(
      name: "AppSession", dependencies: ["AppContracts", "PortfolioCore", "PortfolioIO", "PortfolioPersistence"],
      path: "src/Shared/App/AppSession", exclude: documentation()),
    .target(
      name: "AppPresentation", dependencies: ["AppContracts", "PortfolioCore", "PortfolioIO"],
      path: "src/Shared/App/AppPresentation", exclude: documentation()),
    .target(
      name: "AppCharts", dependencies: ["AnalysisState", "AppContracts", "AppPresentation", "PaymentsState", "PortfolioCore"],
      path: "src/Shared/App/AppCharts", exclude: documentation()),
    .target(
      name: "CockpitPhoneUI",
      dependencies: ["AnalysisState", "AppCharts", "AppContracts", "AppPresentation", "AppSession", "BookingsState", "ImportsState",
                     "PlanningState", "PaymentsState", "MarketDataState", "PortfolioCore", "PortfolioIO", "PortfolioMarketData", "PortfolioPersistence"],
      path: phoneUIRoot, exclude: recursiveDocumentation(phoneUIRoot)),
    .target(name: "AppInterface", dependencies: ["AnalysisState", "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "AppContracts"], path: "src/macOS/AppInterface", exclude: recursiveDocumentation("src/macOS/AppInterface")),
    .target(name: "DesignSystem", dependencies: ["AppContracts", "AppCharts", "AppPresentation", "PortfolioCore"], path: "src/macOS/CockpitApp/DesignSystem", exclude: recursiveDocumentation("src/macOS/CockpitApp/DesignSystem")),
    .target(name: "DesktopPortfolioControls", dependencies: ["AnalysisState", "AppContracts", "AppPresentation", "DesignSystem", "MarketDataState", "PortfolioCore"], path: "src/macOS/DesktopComponents/PortfolioControls", exclude: recursiveDocumentation("src/macOS/DesktopComponents/PortfolioControls")),
    .target(name: "DesktopComponents", dependencies: macAppDependencies + ["AnalysisState", "DesignSystem", "AppCharts", "AppSession", "AppPresentation", "MarketDataState", "DesktopPortfolioControls"], path: "src/macOS/DesktopComponents", exclude: recursiveDocumentation("src/macOS/DesktopComponents") + ["PortfolioControls"]),
    .target(name: "AppContracts", dependencies: ["PortfolioCore"], path: "src/Shared/App/AppContracts", exclude: documentation(), resources: [.process("Resources")]),
    .target(name: "ImportKit", dependencies: ["PortfolioCore"], path: "src/Shared/Importers/ImportKit", exclude: documentation()),
    .target(name: "PDFAdapters", dependencies: ["PortfolioCore", "ImportKit"], path: "src/Shared/Importers/PDF", exclude: recursiveDocumentation("src/Shared/Importers/PDF")),
    .target(name: "ReferenceCases", path: "tests/Support/ReferenceCases", exclude: documentation()),
    .systemLibrary(name: "CSQLite", path: "\(portfolioRoot)/CSQLite"),
    .target(name: "PortfolioCore", path: "\(portfolioRoot)/PortfolioCore", exclude: documentation()),
    .target(
      name: "PortfolioIO", dependencies: ["PortfolioCore", "ImportKit", "PDFAdapters"],
      path: "\(portfolioRoot)/PortfolioIO",
      exclude: documentation(["CSV", "Flex", "Import", "PDF", "XML"])),
    .target(
      name: "PortfolioPersistence", dependencies: ["PortfolioCore", "CSQLite"],
      path: "\(portfolioRoot)/PortfolioPersistence",
      exclude: documentation()),
    .target(name: "PortfolioMarketData", dependencies: ["PortfolioCore"], path: "\(portfolioRoot)/PortfolioMarketData", exclude: documentation()),
    .target(
      name: "CockpitApp",
      dependencies: macAppDependencies + ["DesignSystem", "DesktopComponents", "AppSession"] + featureDependencies + portableStoreDependencies,
      path: "src/macOS/CockpitApp", exclude: recursiveDocumentation("src/macOS/CockpitApp") + ["Features", "DesignSystem"]),
    .executableTarget(
      name: "CockpitLauncher", dependencies: ["CockpitApp"], path: "src/macOS/CockpitLauncher", exclude: documentation()),
    .executableTarget(
      name: "PortfolioChecks",
      dependencies: [
        "PortfolioCore", "PortfolioIO", "PortfolioPersistence", "PortfolioMarketData", "CSQLite", "ReferenceCases",
      ], path: "tests/Checks", exclude: recursiveDocumentation("tests/Checks"),
      // Release checks exercise the optimized libraries; optimizing the harness itself only costs build time.
      swiftSettings: [.unsafeFlags(["-Onone"], .when(configuration: .release))]),
    .testTarget(name: "PortfolioCoreTests", dependencies: ["PortfolioCore"], path: "tests/Unit/PortfolioCoreTests", exclude: documentation()),
  ]
)
