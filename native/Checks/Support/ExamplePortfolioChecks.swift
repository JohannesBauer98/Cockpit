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
    let localPath = ".local/fixtures/Cockpit_Example.xml"
    let pathOverride = ProcessInfo.processInfo.environment["COCKPIT_EXAMPLE_XML"].flatMap {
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
          ? "The Cockpit example is missing at \(localPath). Run python3 tools/prepare-example.py."
          : "COCKPIT_EXAMPLE_XML does not point to an existing XML file.")
    }

    let data = try Data(contentsOf: url)
    guard let source = String(data: data, encoding: .utf8) else {
      throw CheckFailure(description: "The Cockpit example must use UTF-8 encoding.")
    }
    let document = try parsePortfolioXML(source)
    print("Cockpit example: \(url.lastPathComponent)")
    return Self(name: url.deletingPathExtension().lastPathComponent, xml: data, document: document)
  }

  func checkXMLRoundtrip() throws -> Int {
    try require(
      !document.accounts.isEmpty && !document.portfolios.isEmpty
        && !document.securities.isEmpty && !document.transactions.isEmpty,
      "The Cockpit example imports accounts, portfolios, securities, and transactions")
    try require(
      try Data(exportPortfolioXML(document).utf8) == xml,
      "The unedited Cockpit example round-trips byte for byte")
    return 2
  }

  func checkPersistence() throws -> Int {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "cockpit-example-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("portfolio.sqlite")
    do {
      let store = try PortfolioStore.createNew(url)
      try store.save(document, name: name, description: "Imported PP XML")
    }
    let reopened = try PortfolioStore.openExisting(url)
    try require(
      try reopened.read() == document,
      "The Cockpit example survives saving and reopening without data loss")
    return 1
  }
}
