import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

struct ExamplePortfolioFixture {
  private let name: String
  private let xml: Data
  private let document: PortfolioDocument

  static func load() throws -> Self {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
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
          ? "Vermögen-Testdatei fehlt unter \(localPath). Lege sie mit python3 tools/prepare-example.py an."
          : "VERMOEGEN_EXAMPLE_XML verweist auf keine vorhandene XML-Datei.")
    }

    let data = try Data(contentsOf: url)
    guard let source = String(data: data, encoding: .utf8) else {
      throw CheckFailure(description: "Die Vermögen-Testdatei muss UTF-8-kodiert sein.")
    }
    let document = try parsePortfolioXML(source)
    print("Vermögen-Testdatei: \(url.lastPathComponent)")
    return Self(name: url.deletingPathExtension().lastPathComponent, xml: data, document: document)
  }

  func checkXMLRoundtrip() throws -> Int {
    try require(
      !document.accounts.isEmpty && !document.portfolios.isEmpty
        && !document.securities.isEmpty && !document.transactions.isEmpty,
      "Vermögen-Testdatei importiert Konten, Depots, Wertpapiere und Buchungen")
    try require(
      try Data(exportPortfolioXML(document).utf8) == xml,
      "Unveränderte Vermögen-Testdatei behält beim XML-Export jedes Byte")
    return 2
  }

  func checkPersistence() throws -> Int {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "vermoegen-example-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("portfolio.sqlite")
    do {
      let store = try PortfolioStore.createNew(url)
      try store.save(document, name: name, description: "PP-XML importiert")
    }
    let reopened = try PortfolioStore.openExisting(url)
    try require(
      try reopened.read() == document,
      "Vermögen-Testdatei bleibt nach Speichern und erneutem Öffnen vollständig erhalten")
    return 1
  }
}
