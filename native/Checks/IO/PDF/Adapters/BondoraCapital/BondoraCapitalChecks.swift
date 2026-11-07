import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runBondoraCapitalChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                }
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let units: [Unit]
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/bondoracapital", isDirectory: true)
    let context = ImportContext(accountId: "bondora", accountCurrency: "EUR")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
    let oracle = try JSONDecoder().decode(Oracle.self, from: data)
    for sample in oracle.cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty
                && preview.source == "Bondora Capital" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "Bondora Buchungsanzahl \(sample.file): \(preview.errors)")
        if ["Kontoauszug02.txt", "Kontoauszug07.txt", "Kontoauszug08.txt"].contains(sample.file) {
            try require(preview.warnings.isEmpty, "Bondora ausgeglichener Auszug \(sample.file)")
            count += 1
        }
        if ["Kontoauszug01.txt", "Kontoauszug04.txt", "Kontoauszug06.txt", "Kontoauszug10.txt",
            "Kontoauszug15.txt", "Kontoauszug16.txt", "Kontoauszug17.txt"].contains(sample.file)
        {
            try require(preview.warnings.contains { $0.contains("gedruckten Salden") },
                "Bondora meldet den vollständigen Teilbeleg \(sample.file)")
            count += 1
        }
        if ["Kontoauszug15.txt", "Kontoauszug18.txt"].contains(sample.file) {
            try require(preview.warnings.contains { $0.contains("ausgelassen") },
                "Bondora meldet interne Bewegungen \(sample.file)")
            count += 1
        }
        count += 1
        for (actual, expected) in zip(preview.transactions, sample.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let units = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && cents($0.amount) == $1.amount
                    && $0.forexAmount == nil && $0.forexCurrency == nil && $0.exchangeRate == nil
            }
            try require(
                actual.type == expected.type && actual.date == date && actual.currency == expected.currency
                    && cents(actual.amount) == expected.amount && actual.shares == expected.shares
                    && actual.note == expected.note && actual.units.count == expected.units.count && units
                    && actual.ownerType == "account" && actual.ownerId == context.accountId
                    && actual.crossEntryId == nil && actual.securityId == nil && actual.exDate == nil,
                "Bondora Originalbuchung \(sample.file) \(actual.type)")
            count += 1
        }
        let document = PortfolioDocument(
            accounts: [Account(id: context.accountId, name: "Test", currency: "EUR")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let actual = restored.transactions.sorted { $0.id < $1.id }
        let expected = document.transactions.sorted { $0.id < $1.id }
        try require(
            actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerId == $1.ownerId && $0.type == $1.type
                    && $0.amount == $1.amount && $0.currency == $1.currency && $0.date == $1.date
                    && $0.note == $1.note && $0.units == $1.units
            }, "Bondora XML-Rundlauf \(sample.file)")
        count += 1
    }

    let deposits = try text("Kontoauszug07.txt")
    let slash = try text("Kontoauszug10.txt")
    let reserve = try text("Kontoauszug18.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let preview = parsePDFText(raw, context: target)
        try require(
            !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Bondora lehnt \(label) atomar ab")
        count += 1
    }
    let unknown = deposits.replacingOccurrences(of: "Überweisen 15", with: "Unbekannt 15")
    try reject(unknown, "unbekannte Zahlungsart")
    let truncated = deposits.components(separatedBy: .newlines)
        .filter { !$0.hasPrefix("Gesamt ") }.joined(separator: "\n")
    try reject(truncated, "Auszug ohne Tabellenabschluss")
    try reject(
        deposits.replacingOccurrences(of: "Überweisen 5 € 5 €", with: "Überweisen 5 €"),
        "Buchung ohne Zeilensaldo")
    try reject(
        deposits.replacingOccurrences(of: "Überweisen 5 € 5 €", with: "Überweisen 5 $ 5 $"),
        "Fremdwährung")
    try reject(
        slash.replacingOccurrences(of: "02/19/2023 Go", with: "19/02/2023 Go"),
        "ungültige Slash-Datumsreihenfolge")
    try reject(
        slash.replacingOccurrences(of: "02/19/2023 Go", with: "02/19-2023 Go"),
        "gemischte Datumstrennzeichen")
    try reject(
        reserve.replacingOccurrences(of: "Reserve 6.368,73 € 6.368,73 €", with: "Reserve unlesbar"),
        "unvollständigen Reservesaldo")
    try reject(
        deposits.replacingOccurrences(of: "GG288868", with: "ANONYM"),
        "allgemeine Zusammenfassung ohne Bondora-Merkmal")
    try reject(deposits + "\n" + slash, "zusammengesetzten Auszug")
    try reject(deposits, "abweichende Zielwährung", target: ImportContext(accountId: "bondora", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: deposits),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: unknown),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 3 && Set(valid.transactionFileIds.values) == ["valid"],
        "Bondora fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct BondoraCapitalCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bondoracapital"
  static func run() async throws -> Int { try runBondoraCapitalChecks() }
}
