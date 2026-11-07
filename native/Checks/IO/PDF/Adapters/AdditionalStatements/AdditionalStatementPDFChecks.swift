import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runAdditionalStatementPDFChecks() throws -> Int {
    struct Bank: Decodable {
        let bank: String
        let cases: [Document]
        struct Document: Decodable {
            let file: String
            let transactions: [Row]
            let errors: [String]
            let skippedItems: [Skip]
        }
        struct Skip: Decodable {
            let date, amount, shares, currency: String
        }
        struct Row: Decodable {
            let type, date, currency, amount, shares: String
            let isin, securityName, securityCurrency, note, failure, exDate: String?
            let units: [Unit]
        }
        struct Unit: Decodable {
            let type, currency, amount: String
            let forexAmount, forexCurrency, exchangeRate: String?
        }
    }
    let root = ReferenceCase(id: "pdf/additional-statements").directory
    let cases = try JSONDecoder().decode([Bank].self, from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
    let cash = Account(id: "a", name: "Testkonto", currency: "EUR")
    let depot = Portfolio(id: "p", name: "Testdepot", referenceAccountId: cash.id)
    let context = ImportContext(accountId: cash.id, portfolioId: depot.id, accountCurrency: cash.currency)
    func amount(_ text: String, factor: Decimal) -> String? {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
    }
    var checks = 0
    for bank in cases {
        for sample in bank.cases {
            let path = root.appendingPathComponent(bank.bank).appendingPathComponent(sample.file)
            let input = String(decoding: try Data(contentsOf: path), as: UTF8.self)
            let preview = parsePDFText(input, context: context)
            let entries = preview.transactions.filter { $0.crossEntryId == nil || $0.ownerType == "portfolio" }
            try require(sample.errors.isEmpty && preview.errors.isEmpty && entries.count == sample.transactions.count,
                        "PDF \(bank.bank)/\(sample.file): \(preview.errors)")
            checks += 1
            let skipped = preview.skippedItems ?? []
            try require(skipped.count == sample.skippedItems.count, "Originalhinweise: \(bank.bank)/\(sample.file)")
            for (item, original) in zip(skipped, sample.skippedItems) {
                let date = original.date.count == 16 ? original.date + ":00" : original.date
                try require(item.date == date && item.currency == original.currency
                            && amount(item.amount, factor: 100) == original.amount
                            && amount(item.shares, factor: 100_000_000) == original.shares,
                            "Originalhinweis: \(bank.bank)/\(sample.file)")
                checks += 1
            }
            for (entry, original) in zip(entries, sample.transactions) {
                let title = "\(bank.bank)/\(sample.file) \(original.type)"
                let security = preview.securities.first { $0.id == entry.securityId }
                let date = original.date.count == 16 ? original.date + ":00" : original.date
                let unitsMatch = entry.units.count == original.units.count
                    && zip(entry.units, original.units).allSatisfy { unit, reference in
                        unit.type == reference.type && unit.currency == reference.currency
                            && amount(unit.amount, factor: 100) == reference.amount
                            && unit.forexAmount.flatMap { amount($0, factor: 100) } == reference.forexAmount
                            && unit.forexCurrency == reference.forexCurrency
                            && unit.exchangeRate.flatMap { amount($0, factor: 1) } == reference.exchangeRate.flatMap { amount($0, factor: 1) }
                    }
                let exDate = original.exDate.map { $0.count == 16 ? $0 + ":00" : $0 }
                try require(original.failure == nil && entry.type == original.type && entry.currency == original.currency
                            && entry.date == date && entry.note == original.note && entry.exDate == exDate && unitsMatch
                            && amount(entry.amount, factor: 100) == original.amount
                            && amount(entry.shares, factor: 100_000_000) == original.shares
                            && security?.isin == original.isin && security?.name == original.securityName
                            && security?.currency == original.securityCurrency, "PP-Originalbuchung: \(title)")
                if original.type == "BUY" {
                    let payment = preview.transactions.first { $0.ownerType == "account" && $0.crossEntryId == entry.crossEntryId }
                    try require(entry.crossEntryId != nil && payment?.ownerId == cash.id && payment?.amount == entry.amount,
                                "Konto-Gegenbuchung: \(title)")
                    checks += 1
                }
                checks += 1
            }
            var document = PortfolioDocument()
            document.accounts = [cash]
            document.portfolios = [depot]
            document.securities = preview.securities
            document.transactions = preview.transactions
            let restored = try parsePortfolioXML(exportPortfolioXML(document))
            try require(restored.transactions.count == preview.transactions.count,
                        "PP-XML-Rundlauf: \(bank.bank)/\(sample.file)")
            checks += 1
        }
    }
    let crowdestor = try String(contentsOf: root.appendingPathComponent("crowdestor/Kontoauszug01.txt"), encoding: .utf8)
    let original = parsePDFText(crowdestor, context: context)
    try require(original.warnings.count == 1, "Ausgelassene Crowdestor-Auszahlungen sichtbar")
    let changed = crowdestor.replacingOccurrences(of: "Deposit +50.00", with: "Deposit +49.00")
    let mismatch = parsePDFText(changed, context: context)
    try require(!mismatch.errors.isEmpty && mismatch.transactions.isEmpty, "Widersprüchliche Crowdestor-Summe blockiert atomar")
    let suravenir = try String(contentsOf: root.appendingPathComponent("creditmutuelalliancefederale/CompteAChat01.txt"), encoding: .utf8)
    let fees = suravenir.replacingOccurrences(of: "Frais de Versement : 0,00", with: "Frais de Versement : 5,00")
    let unsupported = parsePDFText(fees, context: context)
    try require(!unsupported.errors.isEmpty && unsupported.transactions.isEmpty && unsupported.securities.isEmpty,
                "Suravenir übernimmt keine unbekannte Gebühr")
    return checks + 3
}

struct AdditionalStatementPDFCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.additionalstatementpdf"
  static func run() async throws -> Int { try runAdditionalStatementPDFChecks() }
}
