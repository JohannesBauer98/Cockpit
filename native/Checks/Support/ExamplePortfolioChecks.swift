import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

struct ExamplePortfolioFixture {
  private let name: String
  private let xml: Data
  private let document: PortfolioDocument

  static func load() throws -> Self {
    let root = CheckPaths.repository
    let localPath = ".local/fixtures/Vermoegen_Example.xml"
    let pathOverride = ProcessInfo.processInfo.environment["VERMOEGEN_EXAMPLE_XML"].flatMap {
      $0.isEmpty ? nil : $0
    }
    let path = pathOverride ?? localPath
    let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
      !isDirectory.boolValue
    else {
      throw CheckFailure(
        description: pathOverride == nil
          ? "The Vermögen example is missing at \(localPath). Run python3 tools/prepare-example.py."
          : "VERMOEGEN_EXAMPLE_XML does not point to an existing XML file.")
    }

    let data = try Data(contentsOf: url)
    guard let source = String(data: data, encoding: .utf8) else {
      throw CheckFailure(description: "The Vermögen example must use UTF-8 encoding.")
    }
    let document = try parsePortfolioXML(source)
    print("Vermögen example: \(url.lastPathComponent)")
    return Self(name: url.deletingPathExtension().lastPathComponent, xml: data, document: document)
  }

  func checkXMLRoundtrip() throws -> Int {
    try require(
      !document.accounts.isEmpty && !document.portfolios.isEmpty
        && !document.securities.isEmpty && !document.transactions.isEmpty,
      "The Vermögen example imports accounts, portfolios, securities, and transactions")
    try require(
      try Data(exportPortfolioXML(document).utf8) == xml,
      "The unedited Vermögen example round-trips byte for byte")
    return 2
  }

  func checkPersistence() throws -> Int {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "vermoegen-example-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("portfolio.sqlite")
    do {
      let store = try PortfolioStore.createNew(url)
      try store.save(document, name: name, description: "Imported PP XML")
    }
    let reopened = try PortfolioStore.openExisting(url)
    try require(
      try reopened.read() == document,
      "The Vermögen example survives saving and reopening without data loss")
    return 1
  }
}
