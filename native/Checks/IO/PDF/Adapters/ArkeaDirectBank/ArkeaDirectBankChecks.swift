import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runArkeaDirectBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                    let forexCurrency: String?
                    let forexAmount: String?
                    let exchangeRate: String?
                }
                let type: String
                let date: String
                let amount: String
                let currency: String
                let shares: String
                let isin: String?
                let wkn: String?
                let securityCurrency: String?
                let securityName: String?
                let note: String?
                let source: String?
                let exDate: String?
                let units: [Unit]
                let failure: String?
            }
            let file: String
            let errors: [String]
            let transactions: [Row]
        }
        struct Provenance: Decodable {
            struct Fixture: Decodable {
                let file: String
            }
            let fixtures: [Fixture]
        }
        let cases: [Sample]
        let provenance: Provenance
    }

    let folder = ReferenceCase.resolve("reference/arkeadirectbank", isDirectory: true)
    let oracle = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func scaled(_ value: String?, _ factor: Decimal) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }.map { $0 * factor }
    }
    func timestamp(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }
    var checks = 0
    var discrepancies: [String] = []
    for sample in oracle.cases {
        do {
            let currency = sample.transactions.first?.currency ?? "EUR"
            let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: currency)
            let preview = try parsePDFText(fixture(sample.file), context: context)
            let sourceRows = sample.transactions.filter { $0.failure == nil }
            let actualRows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(sample.errors.isEmpty && sourceRows.count == sample.transactions.count
                        && preview.source == "Arkéa Direct Bank", "Aussteller \(preview.source)")
            try require(preview.errors.isEmpty && actualRows.count == sourceRows.count
                        && (preview.skippedItems ?? []).isEmpty,
                        "Buchungen \(actualRows.count), \(preview.errors)")
            checks += 1
            for (actual, expected) in zip(actualRows, sourceRows) {
                try require(actual.type == expected.type && actual.date == timestamp(expected.date)
                            && scaled(actual.amount, 100) == scaled(expected.amount, 1)
                            && actual.currency == expected.currency
                            && scaled(actual.shares, 100_000_000) == scaled(expected.shares, 1)
                            && actual.note == expected.note && actual.exDate == timestamp(expected.exDate),
                            "Finanzdaten \(actual.type), \(actual.amount), \(actual.shares), \(actual.date), \(actual.note ?? "-"), \(actual.exDate ?? "-")")
                let units = zip(actual.units, expected.units).allSatisfy { unit, original in
                    unit.type == original.type && unit.currency == original.currency
                        && scaled(unit.amount, 100) == scaled(original.amount, 1)
                        && unit.forexCurrency == original.forexCurrency
                        && scaled(unit.forexAmount, 100) == scaled(original.forexAmount, 1)
                        && scaled(unit.exchangeRate, 1) == scaled(original.exchangeRate, 1)
                }
                try require(units && actual.units.count == expected.units.count,
                            "Einheiten \(actual.units)")
                let security = preview.securities.first { $0.id == actual.securityId }
                try require(security?.isin == expected.isin && security?.wkn == expected.wkn && security?.currency == expected.securityCurrency
                            && security?.name == expected.securityName, "Wertpapier \(security?.name ?? "-")")
                if ["BUY", "SELL"].contains(expected.type) {
                    let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                    try require(actual.ownerType == "portfolio" && actual.ownerId == "depot" && actual.crossEntryId != nil
                                && cash.count == 1 && cash[0].ownerId == "cash" && cash[0].type == actual.type
                                && cash[0].date == actual.date && cash[0].amount == actual.amount
                                && cash[0].currency == actual.currency && cash[0].securityId == actual.securityId
                                && cash[0].units.isEmpty && cash[0].shares == "0",
                                "Gegenbuchung")
                } else {
                    try require(actual.ownerType == "account" && actual.ownerId == "cash", "Kontobuchung")
                }
                checks += 4
            }
            let document = PortfolioDocument(
                baseCurrency: currency, securities: preview.securities,
                accounts: [Account(id: "cash", name: "Konto", currency: currency)],
                portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
                transactions: preview.transactions)
            let restored = try parsePortfolioXML(exportPortfolioXML(document))
            let actual = restored.transactions.sorted { $0.id < $1.id }
            let expected = document.transactions.sorted { $0.id < $1.id }
            try require(actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId
                    && $0.type == $1.type && $0.amount == $1.amount && $0.currency == $1.currency
                    && $0.date == $1.date && $0.note == $1.note && $0.units == $1.units
                    && $0.securityId == $1.securityId && $0.shares == $1.shares && $0.exDate == $1.exDate
                    && ($0.crossEntryId == nil) == ($1.crossEntryId == nil)
            }, "XML-Rundlauf")
            checks += 1
        } catch {
            discrepancies.append("\(sample.file): \(error)")
        }
    }
    try require(discrepancies.isEmpty, "Arkéa Direct Bank\n" + discrepancies.joined(separator: "\n"))
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let pairOracle = try JSONDecoder().decode(
        [Oracle].self, from: Data(contentsOf: folder.appendingPathComponent("batch.pp-0.90.0.json")))
    for group in pairOracle {
        let names = group.provenance.fixtures.map(\.file)
        let inputs = try names.map { PDFImportInput(id: $0, filename: $0, text: try fixture($0)) }
        let batch = parsePDFBatch(inputs, context: context)
        let selected = assembleImportBatch(batch, including: Set(names))
        let trades = selected.preview.transactions.filter { $0.ownerType == "portfolio" }
        let oracle = group.cases.flatMap(\.transactions)
        try require(group.cases.allSatisfy { $0.errors.isEmpty }
                    && selected.preview.errors.isEmpty && trades.count == oracle.count
                    && selected.preview.transactions.count == 2 * trades.count
                    && selected.preview.warnings.contains(where: { $0.contains("zusammengeführt") }),
                    "Arkéa TTF-Paar \(names)")
        checks += 1
        for (trade, row) in zip(trades, oracle) {
            let security = selected.preview.securities.first { $0.id == trade.securityId }
            let cash = selected.preview.transactions.filter {
                $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId
            }
            let source = Set(row.source?.components(separatedBy: "; ") ?? [])
            try require(trade.type == row.type && trade.date == timestamp(row.date)
                        && scaled(trade.amount, 100) == scaled(row.amount, 1)
                        && scaled(trade.shares, 100_000_000) == scaled(row.shares, 1)
                        && trade.note == row.note && trade.currency == row.currency
                        && security?.isin == row.isin && security?.name == row.securityName,
                        "Arkéa zusammengeführte Finanzdaten \(names)")
            let units = zip(trade.units, row.units).allSatisfy { actual, expected in
                actual.type == expected.type && actual.currency == expected.currency
                    && scaled(actual.amount, 100) == scaled(expected.amount, 1)
            }
            try require(units && trade.units.count == row.units.count && cash.count == 1
                        && cash[0].amount == trade.amount && cash[0].note == trade.note && cash[0].units.isEmpty
                        && selected.transactionSourceFileIds[trade.id] == source
                        && selected.transactionSourceFileIds[cash[0].id] == source,
                        "Arkéa Gegenbuchung und Herkunft \(names)")
            checks += 2
        }
    }

    let trade = try fixture("Achat07.txt")
    let tax = try fixture("AchatTaxesTreatment07.txt")
    let stock = try fixture("Achat02.txt")
    let dividend = try fixture("Dividende03.txt")
    let cash = try fixture("Deposit01.txt")
    let tradeInput = PDFImportInput(id: "trade", filename: "Achat07.txt", text: trade)
    func checkBatch(_ taxText: String, _ label: String, extraTrade: Bool = false) throws -> ImportBatchSelection {
        let taxInput = PDFImportInput(id: "tax", filename: "Steuer.txt", text: taxText)
        var inputs = [taxInput, tradeInput]
        if extraTrade {
            inputs.append(PDFImportInput(id: "duplicate", filename: "Kaufkopie.txt", text: trade))
        }
        let batch = parsePDFBatch(inputs, context: context)
        try require(batch.securities.count == 1, "Arkéa legt Wertpapier im Fall \(label) nur einmal an")
        checks += 1
        return assembleImportBatch(batch, including: Set(inputs.map(\.id)))
    }
    let wrongDay = try checkBatch(tax.replacingOccurrences(of: "22-04-2020 Taxe", with: "23-04-2020 Taxe"), "anderer Tag")
    let wrongBase = try checkBatch(tax.replacingOccurrences(of: "1 765,00 €", with: "1 765,01 €"), "andere Bemessungsgrundlage")
    let wrongShares = try checkBatch(tax.replacingOccurrences(of: "TTF : 100", with: "TTF : 101"), "andere Stückzahl")
    for unpaired in [wrongDay, wrongBase, wrongShares] {
        try require(unpaired.preview.errors.isEmpty && unpaired.preview.transactions.count == 3
                    && unpaired.preview.transactions.contains(where: { $0.type == "TAXES" }),
                    "Arkéa verbucht nicht passende Steuer separat")
        checks += 1
    }
    let wrongCurrency = try checkBatch(tax.replacingOccurrences(of: "1 765,00 €", with: "1 765,00 USD"), "andere Währung")
    try require(!wrongCurrency.preview.errors.isEmpty
                && wrongCurrency.preview.transactions.count == 2
                && wrongCurrency.preview.transactions.allSatisfy { $0.type == "BUY" },
                "Arkéa sperrt TTF mit nicht belegter Fremdwährung")
    let ambiguous = try checkBatch(tax, "mehrdeutiger Handel", extraTrade: true)
    try require(ambiguous.preview.errors.isEmpty && ambiguous.preview.transactions.count == 5
                && ambiguous.preview.warnings.contains(where: { $0.contains("mehrdeutig") }),
                "Arkéa führt mehrdeutige Auswahl nicht zusammen")

    let selectable = parsePDFBatch(
        [PDFImportInput(id: "tax", filename: "Steuer.txt", text: tax), tradeInput], context: context)
    let justTax = assembleImportBatch(selectable, including: ["tax"])
    let justTrade = assembleImportBatch(selectable, including: ["trade"])
    try require(justTax.preview.errors.isEmpty && justTax.preview.securities.count == 1
                && justTax.preview.transactions.count == 1 && justTax.preview.transactions[0].type == "TAXES"
                && justTax.preview.transactions[0].amount == "5.3"
                && justTrade.preview.errors.isEmpty && justTrade.preview.securities.count == 1
                && justTrade.preview.transactions.count == 2 && justTrade.preview.transactions[0].amount == "1768.9",
                "Arkéa Auswahl erhält Einzelbelege unabhängig")

    let sale = trade.replacingOccurrences(of: "Sens Achat", with: "Sens Vente")
        .replacingOccurrences(of: "1 768,90 € 1 768,90 €", with: "1 761,10 € 1 761,10 €")
    let sold = parsePDFBatch(
        [PDFImportInput(id: "sale", filename: "Verkauf.txt", text: sale),
         PDFImportInput(id: "tax", filename: "Steuer.txt", text: tax)], context: context)
    let salePreview = assembleImportBatch(sold, including: ["sale", "tax"])
    try require(salePreview.preview.errors.isEmpty && salePreview.preview.transactions.count == 2
                && salePreview.preview.transactions.allSatisfy { $0.type == "SELL" && $0.amount == "1755.8" },
                "Arkéa zieht TTF bei Verkauf vom Erlös ab")

    func reject(_ raw: String, _ label: String) throws {
        let result = parsePDFText(raw, context: context)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "Arkéa sperrt \(label)")
        checks += 1
    }
    try reject(stock.replacingOccurrences(of: "4 827,34 € 4 827,34 €", with: "4 827,34 € 4 827,35 €"), "abweichenden zweiten Nettobetrag")
    try reject(stock.replacingOccurrences(of: "Quantité 450", with: "Quantité 451"), "abweichende Handelsstückzahl")
    try reject(stock.replacingOccurrences(of: "Courtage et Commission 9,64 €", with: "Courtage et Commission 9,64 USD"), "unbelegte Fremdwährungsgebühr")
    try reject(dividend.replacingOccurrences(of: "0,21 EUR", with: "0,22 EUR"), "abweichenden Stückertrag")
    try reject(tax.replacingOccurrences(of: "Montant de la TTF: 5,30", with: "Montant de la TTF: 5,31"), "abweichenden TTF-Betrag")
    try reject(cash.replacingOccurrences(of: "05/10 VERSEMENT 3 000,00", with: "05/10 VERSEMENT"), "unvollständige Kontozeile")
    try reject(cash.replacingOccurrences(of: "Total des mouvements 17 358,68", with: "Total des mouvements 17 358,69"), "abweichende Auszugssumme")
    try reject(trade + "\n" + tax, "zusammengesetzte Einzeldatei")
    let mismatch = parsePDFText(cash.replacingOccurrences(of: "5 315,65", with: "5 315,66"), context: context)
    try require(mismatch.errors.isEmpty && mismatch.transactions.count == 9
                && mismatch.warnings.contains(where: { $0.contains("Endsaldo") }),
                "Arkéa meldet Saldenabweichung")
    return checks + 5
}

struct ArkeaDirectBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.arkeadirectbank"
  static func run() async throws -> Int { try runArkeaDirectBankChecks() }
}
