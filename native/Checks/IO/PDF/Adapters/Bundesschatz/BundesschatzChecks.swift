import Foundation
import PortfolioCore
import PortfolioIO

func runBundesschatzChecks() throws -> Int {
    struct Original: Decodable {
        struct Fixture: Decodable {
            struct Entry: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                }
                let type: String
                let currency: String
                let amount: String
                let shares: String
                let date: String
                let note: String?
                let units: [Unit]
                let failure: String?
            }
            let file: String
            let transactions: [Entry]
            let errors: [String]
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/bundesschatz")
    let original = try JSONDecoder().decode(
        Original.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
    let context = ImportContext(accountId: "schatz", accountCurrency: "EUR")
    let locale = Locale(identifier: "en_US_POSIX")
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: locale).map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }

    try require(original.cases.map(\.file).sorted() == [
        "EinUndAuszahlungen01.txt", "EinUndAuszahlungen02.txt", "Kontoauszug01.txt",
    ], "Bundesschatz: öffentliches Originalinventar")
    var checks = 1
    for fixture in original.cases {
        let preview = try parsePDFText(input(fixture.file), context: context)
        try require(
            preview.source == "Bundesschatz" && preview.errors.isEmpty && fixture.errors.isEmpty
                && preview.warnings.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == fixture.transactions.count,
            "Bundesschatz: Belegerkennung und Originalbuchungsanzahl \(fixture.file): \(preview.errors)")
        checks += 1
        for (actual, expected) in zip(preview.transactions, fixture.transactions) {
            let units = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && cents($0.amount) == $1.amount
                    && $0.forexAmount == nil && $0.forexCurrency == nil && $0.exchangeRate == nil
            }
            let expectedDate = expected.date.count == 16 ? expected.date + ":00" : expected.date
            try require(
                expected.failure == nil && actual.type == expected.type && actual.currency == expected.currency
                    && cents(actual.amount) == expected.amount && cents(actual.shares) == expected.shares
                    && actual.date == expectedDate && actual.note == expected.note
                    && units && actual.units.count == expected.units.count
                    && actual.ownerId == context.accountId && actual.ownerType == "account"
                    && actual.securityId == nil && actual.crossEntryId == nil && actual.exDate == nil,
                "Bundesschatz: Originalbuchung \(fixture.file) vom \(expectedDate)")
            checks += 1
        }
        let document = PortfolioDocument(
            accounts: [Account(id: context.accountId, name: "Test", currency: "EUR")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let restoredByID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
        try require(
            restoredByID.count == document.transactions.count && document.transactions.allSatisfy { previous in
                guard let current = restoredByID[previous.id] else { return false }
                return current.ownerId == previous.ownerId && current.type == previous.type
                    && cents(current.amount) == cents(previous.amount) && current.currency == previous.currency
                    && current.date == previous.date && current.note == previous.note && current.units == previous.units
            }, "Bundesschatz: XML-Rundlauf \(fixture.file)")
        checks += 1
    }

    let account = try input("Kontoauszug01.txt")
    let transfer = try input("EinUndAuszahlungen01.txt")
    func reject(_ source: String, _ search: String, _ replacement: String, _ explanation: String) throws {
        try require(source.contains(search), "Bundesschatz: Mutationsgrundlage \(explanation)")
        let result = parsePDFText(source.replacingOccurrences(of: search, with: replacement), context: context)
        try require(
            result.source == "Bundesschatz" && result.errors.count == 1
                && result.transactions.isEmpty && result.securities.isEmpty,
            "Bundesschatz: \(explanation) sperrt den ganzen Beleg")
        checks += 2
    }
    try reject(transfer, "Auszahlung -2.531,91", "Auszahlung 2.531,91", "Widersprüchliches Vorzeichen")
    try reject(transfer, "Auszahlung -2.531,91", "Storno -2.531,91", "Unbekannte Zahlungsart")
    try reject(transfer, "12.01.2026 Auszahlung", "12.02.2026 Auszahlung", "Buchung außerhalb des Zeitraums")
    try reject(transfer, "Währung: EUR", "Währung: CHF", "Fremdwährungsbeleg")
    try reject(transfer, "Seite 1 / 1", "Seite 1 / 2", "Unvollständiges Seiteninventar")
    try reject(account, "4,23 27,5% 1,16 3,07", "4,23 27,5% 1,17 3,07", "Widersprüchliche Steuer")
    try reject(account, "3,07 2.531,91", "3,07 2.531,92", "Widersprüchliche Gesamtsumme")
    try reject(account, "5.033,44 nein", "5.033,44 ja", "Zins vor Fälligkeit")
    let wrongAccount = parsePDFText(transfer, context: ImportContext(accountId: "schatz", accountCurrency: "USD"))
    let emptyAccount = parsePDFText(transfer, context: ImportContext(accountId: ""))
    let merged = parsePDFText(transfer + "\n" + account, context: context)
    try require(
        [wrongAccount, emptyAccount, merged].allSatisfy { !$0.errors.isEmpty && $0.transactions.isEmpty },
        "Bundesschatz: Zielkonto und eindeutige Beleggrenzen")
    checks += 1
    let futureOnly = account.replacingOccurrences(of: " ja", with: " nein")
    let future = parsePDFText(futureOnly, context: context)
    try require(
        future.errors.isEmpty && future.transactions.isEmpty && future.warnings.count == 1,
        "Bundesschatz: Offene Zinsen bleiben vollständig ungebucht")
    checks += 1
    let crlf = parsePDFText(transfer.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
    try require(crlf.errors.isEmpty && crlf.transactions.count == 2, "Bundesschatz: CRLF-Beleg")
    checks += 1
    return checks
}

struct BundesschatzCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bundesschatz"
  static func run() async throws -> Int { try runBundesschatzChecks() }
}
