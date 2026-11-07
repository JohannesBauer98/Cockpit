import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runDeliveryReversalChecks() throws -> Int {
  struct Original: Decodable {
    struct Scenario: Decodable {
      let id: String
      let type: String
      let net: String
      let gross: String
      let grossPreserved: Bool
      let metadataPreserved: Bool
    }
    let cases: [Scenario]
  }
  let source = try JSONDecoder().decode(
    Original.self, from: Data(contentsOf: ReferenceCase(id: "xml/delivery-reversal").file("oracle/delivery-reversal")))
  let inputs: [String: (Bool, String, String, String, Bool)] = [
    "einfach-ein": (true, "100", "0", "0", false),
    "einfach-aus": (false, "50", "0", "0", false),
    "kosten-ein": (true, "107.5", "3.5", "4", false),
    "kosten-aus": (false, "92.5", "3.5", "4", false),
    "fx-ein": (true, "94", "2", "2", true),
    "fx-aus": (false, "86", "2", "2", true),
    "null-aus": (true, "2", "0.5", "0.5", false),
  ]
  var count = 0
  for sample in source.cases {
    guard let (inbound, amount, fee, tax, foreign) = inputs[sample.id] else {
      throw CheckFailure(description: "Unbekannter Lieferfall \(sample.id)")
    }
    var units: [TransactionUnit] = []
    if fee != "0" { units.append(.init(type: "FEE", amount: fee, currency: "EUR")) }
    if tax != "0" { units.append(.init(type: "TAX", amount: tax, currency: "EUR")) }
    if foreign {
      units.append(.init(
        type: "GROSS_VALUE", amount: "90", currency: "EUR",
        forexAmount: "100", forexCurrency: "USD", exchangeRate: "0.9"))
    }
    let row = Transaction(
      id: "delivery", ownerType: "portfolio", ownerId: "p",
      type: inbound ? "DELIVERY_INBOUND" : "DELIVERY_OUTBOUND", date: "2025-04-02T11:13:00",
      amount: amount, currency: "EUR", shares: "1.25", securityId: "s", note: "Lieferbeleg", units: units)
    let document = PortfolioDocument(
      securities: [.init(id: "s", name: "Synthetic", currency: foreign ? "USD" : "EUR")],
      accounts: [.init(id: "a", name: "Konto", currency: "EUR")],
      portfolios: [.init(id: "p", name: "Depot", referenceAccountId: "a")], transactions: [row])
    let originalXML = try exportPortfolioXML(document).replacingOccurrences(
      of: "<note>Lieferbeleg</note>",
      with: "<note>Lieferbeleg</note><source>synthetisch.pdf</source><!-- Liefermetadaten -->")
    let imported = try parsePortfolioXML(originalXML)
    let preview = try previewDeliveryReversal(imported, transactionId: row.id)
    func cents(_ amount: String) -> String {
      NSDecimalNumber(decimal: Decimal(string: amount)! * 100).stringValue
    }
    try require(sample.grossPreserved && sample.metadataPreserved && preview.after.type == sample.type
      && cents(preview.after.amount) == sample.net && cents(preview.grossAmount) == sample.gross,
      "Lieferumkehr entspricht PP bei \(sample.id)")
    count += 1
    var sameMetadata = preview.after
    sameMetadata.type = preview.before.type
    sameMetadata.amount = preview.before.amount
    try require(sameMetadata == preview.before, "Lieferung behält alle Identitäts- und Fachfelder")
    count += 1
    let updated = try applyDeliveryReversal(preview, to: imported)
    let xml = try exportPortfolioXML(updated)
    let roundtrip = try parsePortfolioXML(xml)
    try require(xml.contains("<source>synthetisch.pdf</source>") && xml.contains("<!-- Liefermetadaten -->")
      && roundtrip.transactions.first?.id == row.id && roundtrip.transactions.first?.units == row.units
      && roundtrip.transactions.first?.type == sample.type, "Liefermetadaten im XML-Rundlauf")
    count += 1
    let again = try previewDeliveryReversal(updated, transactionId: row.id)
    try require(again.after == preview.before, "Zweimalige Lieferumkehr stellt die Originalbuchung wieder her")
    count += 1

    var stale = imported
    stale.transactions[0].note = "Nach Vorschau"
    do {
      _ = try applyDeliveryReversal(preview, to: stale)
      throw CheckFailure(description: "Veraltete Lieferumkehr übernommen")
    } catch is PortfolioIOError {
      count += 1
    }
  }
  let row = Transaction(
    id: "d", ownerType: "portfolio", ownerId: "p", type: "DELIVERY_INBOUND",
    date: "2025-04-02T11:13:00", amount: "5", currency: "EUR", shares: "1", securityId: "s")
  let document = PortfolioDocument(
    securities: [.init(id: "s", name: "Wertpapier", currency: "EUR")],
    portfolios: [.init(id: "p", name: "Depot")], transactions: [row])
  let unsupported: [(inout Transaction) -> Void] = [
    { $0.crossEntryId = "x" }, { $0.type = "BUY" }, { $0.ownerType = "account" },
    { $0.currency = "USD" }, { $0.shares = "0" }, { $0.amount = "0.005" },
    { $0.units = [.init(type: "TAX", amount: "3", currency: "EUR")] },
    { $0.units = [.init(type: "FEE", amount: "1", currency: "USD")] },
    { $0.units = [.init(type: "GROSS_VALUE", amount: "7", currency: "EUR")] },
  ]
  for (index, change) in unsupported.enumerated() {
    var invalid = document
    change(&invalid.transactions[0])
    do {
      _ = try previewDeliveryReversal(invalid, transactionId: row.id)
      throw CheckFailure(description: "Ungültige Lieferung akzeptiert: \(index)")
    } catch is PortfolioCalculationError {
      count += 1
    }
  }
  print("Lieferumkehr: \(count) Prüfungen")
  return count
}

struct DeliveryReversalCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.deliveryreversal"
  static func run() async throws -> Int { try runDeliveryReversalChecks() }
}
