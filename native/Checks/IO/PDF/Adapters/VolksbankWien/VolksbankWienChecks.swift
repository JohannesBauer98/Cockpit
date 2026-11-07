import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runVolksbankWienChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let amount: String
                    let currency: String
                    let forexAmount: String?
                    let forexCurrency: String?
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
                let exDate: String?
                let units: [Unit]
            }
            let file: String
            let errors: [String]
            let transactions: [Row]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/volksbankwien", isDirectory: true)
    let samples = try ["original.pp-0.90.0.json", "synthetic.pp-0.90.0.json"].flatMap {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: folder.appendingPathComponent($0))).cases
    }
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func scaled(_ value: String?, _ factor: Decimal) -> String? {
        value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
            .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
    }
    func timestamp(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }
    var count = 0
    for sample in samples {
        let preview = try parsePDFText(text(sample.file), context: context)
        let txs = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.source == "Volksbank Wien AG"
                && txs.count == sample.transactions.count && (preview.skippedItems ?? []).isEmpty,
            "Volksbank Wien Beleg \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(txs, sample.transactions) {
            try require(
                actual.type == expected.type && actual.date == timestamp(expected.date)
                    && scaled(actual.amount, 100) == expected.amount
                    && actual.currency == expected.currency
                    && scaled(actual.shares, 100_000_000) == expected.shares
                    && actual.note == expected.note && actual.exDate == timestamp(expected.exDate),
                "Volksbank Wien Finanzdaten \(sample.file)")
            let units = zip(actual.units, expected.units).allSatisfy { unit, original in
                unit.type == original.type && unit.currency == original.currency
                    && scaled(unit.amount, 100) == original.amount
                    && unit.forexCurrency == original.forexCurrency
                    && scaled(unit.forexAmount, 100) == original.forexAmount
                    && scaled(unit.exchangeRate, 1) == scaled(original.exchangeRate, 1)
            }
            try require(units && actual.units.count == expected.units.count, "Volksbank Wien Einheiten \(sample.file)")
            let security = preview.securities.first { $0.id == actual.securityId }
            try require(
                security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.currency == expected.securityCurrency && security?.name == expected.securityName,
                "Volksbank Wien Wertpapier \(sample.file)")
            if let pair = actual.crossEntryId {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(
                    actual.ownerType == "portfolio" && actual.ownerId == "depot"
                        && cash.count == 1 && cash[0].ownerId == "cash" && cash[0].type == actual.type
                        && cash[0].date == actual.date && cash[0].amount == actual.amount
                        && cash[0].currency == actual.currency && cash[0].securityId == actual.securityId
                        && cash[0].units.isEmpty && cash[0].shares == "0",
                    "Volksbank Wien Gegenbuchung \(sample.file)")
            } else {
                try require(actual.ownerType == "account" && actual.ownerId == "cash",
                    "Volksbank Wien Kontobuchung \(sample.file)")
            }
            count += 4
        }
        let document = PortfolioDocument(
            securities: preview.securities,
            accounts: [Account(id: "cash", name: "Konto", currency: "EUR")],
            portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let actual = restored.transactions.sorted { $0.id < $1.id }
        let expected = document.transactions.sorted { $0.id < $1.id }
        try require(
            actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId
                    && $0.type == $1.type && $0.amount == $1.amount && $0.currency == $1.currency
                    && $0.date == $1.date && $0.note == $1.note && $0.units == $1.units
                    && $0.exDate == $1.exDate
                    && $0.securityId == $1.securityId && $0.shares == $1.shares
                    && ($0.crossEntryId == nil) == ($1.crossEntryId == nil)
            }, "Volksbank Wien XML-Rundlauf \(sample.file)")
        count += 1
    }

    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty
                && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty,
            "Volksbank Wien lehnt \(label) atomar ab")
        count += 1
    }
    let buy = try text("Kauf01.txt")
    let dividend = try text("Dividende01.txt")
    let badFee = buy.replacingOccurrences(of: "Fondskaufspesen: -2,92", with: "Fondskaufspesen: -2,93")
    try reject(badFee, "widersprüchliche Kaufspesen")
    try reject(
        buy.replacingOccurrences(of: "Kurs: 305,83 EUR", with: "Kurs: 305,83 USD"),
        "nicht belegte Kurswährung")
    try reject(
        buy.replacingOccurrences(of: "Schlusstag: 12.10.2022", with: "Schlusstag: 32.10.2022"),
        "ungültigen Schlusstag")
    try reject(
        dividend.replacingOccurrences(of: "-9,53 EUR", with: "-9,54 EUR"),
        "widersprüchliche Dividendenbelastung")
    try reject(
        dividend.replacingOccurrences(of: "Extag: 10.11.2022", with: "Extag: 16.11.2022"),
        "Ex-Datum nach Valuta")
    try reject(
        dividend.replacingOccurrences(of: "KESt Ausländische Dividende: -0,26", with: "KESt Ausländische Dividende: 0,26"),
        "Steuer ohne Abzugsvorzeichen")
    try reject(
        dividend + "\nZu Gunsten IBAN AT00 0000 0000 0000 0000 20,47 EUR\n",
        "mehrdeutige Belastungsrichtung")
    try reject(buy + "\nStornoabrechnung\n", "Storno")
    try reject(buy + "\n" + dividend, "zusammengesetzten Beleg")
    try reject(buy.replacingOccurrences(of: "VOLKSBANK WIEN AG", with: "Andere Bank"), "fehlenden Absender")
    try reject(buy, "fehlendes Depot", target: ImportContext(accountId: "cash", accountCurrency: "EUR"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "dividend", filename: "Ertrag.pdf", text: dividend),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: badFee),
    ], context: context)
    let all = assembleImportBatch(batch, including: ["buy", "dividend", "bad"])
    let accepted = assembleImportBatch(batch, including: ["buy", "dividend"])
    try require(
        !all.preview.errors.isEmpty && accepted.preview.errors.isEmpty
            && accepted.preview.transactions.count == 4 && accepted.preview.securities.count == 1
            && Set(accepted.transactionFileIds.values) == ["buy", "dividend"],
        "Volksbank Wien fehlerfreie Dateien und gemeinsames Wertpapier bleiben im Stapel auswählbar")
    return count + 1
}

struct VolksbankWienCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.volksbankwien"
  static func run() async throws -> Int { try runVolksbankWienChecks() }
}
