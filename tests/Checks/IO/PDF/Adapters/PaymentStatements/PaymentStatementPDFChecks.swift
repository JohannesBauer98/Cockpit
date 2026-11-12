import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runPaymentStatementPDFChecks() throws -> Int {
  struct Report: Decodable {
    let bank: String
    let cases: [Sample]
  }
  struct Sample: Decodable {
    let file: String
    let transactions: [Row]
    let errors: [String]
  }
  struct Row: Decodable {
    let date, type, amount, currency: String
    let note, failure: String?
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type, currency, amount: String
  }

  let root = ReferenceCase(id: "pdf/payment-statements").directory
  let golden = try Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json"))
  let reports = try JSONDecoder().decode([Report].self, from: golden)
  try require(
    Dictionary(uniqueKeysWithValues: reports.map { ($0.bank, $0.cases.count) })
      == ["swisscardaecs": 3, "estateguru": 7, "advanziabank": 5, "jtdirektbank": 8],
    "Karten- und Kreditplattform-Korpus vollständig")
  var checks = 1
  for report in reports {
    let currency = report.bank == "swisscardaecs" ? "CHF" : "EUR"
    let account = Account(id: "a", name: "Testkonto", currency: currency)
    let context = ImportContext(accountId: account.id, accountCurrency: currency)
    for sample in report.cases {
      let label = "\(report.bank)/\(sample.file)"
      let input = String(
        decoding: try Data(contentsOf: root.appendingPathComponent(label)), as: UTF8.self)
      let preview = parsePDFText(input, context: context)
      if ["jtdirektbank/Kontoauszug04.txt", "jtdirektbank/Kontoauszug05.txt"].contains(label) {
        try require(
          preview.errors.contains(where: { $0.contains("Storno, separat belastete Steuer") })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "\(label) Storno und separate Steuer atomar geschützt")
        checks += 1
        continue
      }
      try require(
        sample.errors.isEmpty && preview.errors.isEmpty
          && preview.transactions.count == sample.transactions.count
          && !preview.transactions.isEmpty && preview.securities.isEmpty,
        "\(label): \(preview.errors)")
      checks += 1
      for (entry, original) in zip(preview.transactions, sample.transactions) {
        let amount = Decimal(string: entry.amount, locale: Locale(identifier: "en_US_POSIX"))
        let date = original.date.count == 16 ? original.date + ":00" : original.date
        let unitsMatch =
          entry.units.count == original.units.count
          && zip(entry.units, original.units).allSatisfy { unit, reference in
            let value = Decimal(string: unit.amount, locale: Locale(identifier: "en_US_POSIX"))
            return unit.type == reference.type && unit.currency == reference.currency
              && value.map { NSDecimalNumber(decimal: $0 * 100).stringValue } == reference.amount
          }
        try require(
          original.failure == nil && unitsMatch && entry.date == date && entry.type == original.type
            && entry.currency == original.currency && entry.note == original.note
            && amount.map { NSDecimalNumber(decimal: $0 * 100).stringValue } == original.amount
            && entry.ownerId == account.id && entry.securityId == nil,
          "\(label) Originalbuchung \(entry.date) \(entry.type) \(entry.amount)")
        checks += 1
      }
      var document = PortfolioDocument()
      document.accounts = [account]
      document.transactions = preview.transactions
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == preview.transactions.count, "\(label) PP-XML-Rundlauf")
      checks += 1
    }
  }
  let cardInput = try String(
    contentsOf: root.appendingPathComponent("swisscardaecs/Kreditkartenabrechnung01.txt"),
    encoding: .utf8)
  let swiss = ImportContext(accountId: "a", accountCurrency: "CHF")
  let wrongTotal = cardInput.replacingOccurrences(
    of: "Total neue Transaktionen 193.40", with: "Total neue Transaktionen 193.41")
  let rejectedCard = parsePDFText(wrongTotal, context: swiss)
  try require(
    !rejectedCard.errors.isEmpty && rejectedCard.transactions.isEmpty,
    "Swisscard-Gesamtsumme blockiert den Auszug atomar")

  let estateInput = try String(
    contentsOf: root.appendingPathComponent("estateguru/Kontoauszug01.txt"), encoding: .utf8)
  let eur = ImportContext(accountId: "a", accountCurrency: "EUR")
  let excerpt = parsePDFText(estateInput, context: eur)
  try require(
    excerpt.errors.isEmpty && excerpt.warnings.count == 1, "Estateguru-Saldolücke wird angezeigt")
  let unknown = estateInput.replacingOccurrences(
    of: "Einzahlung Genehmigt €", with: "Umbuchung Genehmigt €")
  let rejectedEstate = parsePDFText(unknown, context: eur)
  try require(
    !rejectedEstate.errors.isEmpty && rejectedEstate.transactions.isEmpty,
    "Estateguru mit unbekannter Zeile blockiert den Auszug atomar")
  return checks + 3
}

struct PaymentStatementPDFCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.paymentstatementpdf"
  static func run() async throws -> Int { try runPaymentStatementPDFChecks() }
}
