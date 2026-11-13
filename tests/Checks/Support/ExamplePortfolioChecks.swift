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
    let defaultPath = "src/reference/fixtures/synthetic.xml"
    let pathOverride = ["COCKPIT_EXAMPLE_XML", "VERMOEGEN_EXAMPLE_XML"]
      .compactMap { ProcessInfo.processInfo.environment[$0] }
      .first { !$0.isEmpty }
    let path = pathOverride ?? defaultPath
    let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
      !isDirectory.boolValue
    else {
      throw CheckFailure(
        description: pathOverride == nil
          ? "The example XML is missing at \(defaultPath)."
          : "The selected example XML does not point to an existing file.")
    }

    let data = try Data(contentsOf: url)
    guard let source = String(data: data, encoding: .utf8) else {
      throw CheckFailure(description: "The example portfolio must use UTF-8 encoding.")
    }
    let document = try parsePortfolioXML(source)
    print("Example portfolio: \(url.lastPathComponent)")
    return Self(name: url.deletingPathExtension().lastPathComponent, xml: data, document: document)
  }

  func checkXMLRoundtrip() throws -> Int {
    try require(
      !document.accounts.isEmpty && !document.portfolios.isEmpty
        && !document.securities.isEmpty && !document.transactions.isEmpty,
      "The example portfolio imports accounts, portfolios, securities, and transactions")
    try require(
      try Data(exportPortfolioXML(document).utf8) == xml,
      "The unedited example portfolio round-trips byte for byte")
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
      "The example portfolio survives saving and reopening without data loss")
    try require(try Data(exportPortfolioXML(reopened.read()).utf8) == xml,
      "The persisted example retains the exact PP XML interchange source")
    return 2
  }
}
