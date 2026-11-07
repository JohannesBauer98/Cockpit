import Foundation
import PortfolioCore
import PortfolioIO

func runSchelhammerCapitalBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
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
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let exDate: String?
                let isin: String?
                let wkn: String?
                let securityName: String?
                let securityCurrency: String?
                let units: [Unit]
                let failure: String?
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
            let skippedItems: [Skipped]
            struct Skipped: Decodable {
                let reason: String
                let date: String
                let amount: String
                let currency: String
                let shares: String
            }
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/schelhammercapitalbankag")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let account = Account(id: "schelhammer-eur", name: "EUR", currency: "EUR")
    let depot = Portfolio(id: "schelhammer-depot", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: account.currency)
    let locale = Locale(identifier: "en_US_POSIX")
    func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
    }
    func date(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }

    let fixtureNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .filter { $0.hasSuffix(".txt") && !$0.hasPrefix("synthetic-") }
    try require(fixtureNames.count == 6 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "Schelhammer Capital Bank: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    for fixture in original.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Schelhammer Capital Bank" && fixture.errors.isEmpty,
            "Schelhammer Capital Bank: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Schelhammer Capital Bank: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "Schelhammer Capital Bank: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
        checks += 1
        for (index, entries) in zip(primary, fixture.transactions).enumerated() {
            let (actual, expected) = entries
            let security = preview.securities.first { $0.id == actual.securityId }
            let expectedUnits = expected.units
            let matchesUnits = zip(actual.units, expectedUnits).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && number($0.amount, scale: 100) == number($1.amount)
                    && $0.forexCurrency == $1.forexCurrency && number($0.forexAmount, scale: 100) == number($1.forexAmount)
                    && number($0.exchangeRate) == number($1.exchangeRate)
            }
            let key = "\(fixture.file) #\(index + 1)"
            try require(expected.failure == nil && actual.type == expected.type && actual.date == date(expected.date)
                    && actual.currency == expected.currency && number(actual.amount, scale: 100) == number(expected.amount)
                    && number(actual.shares, scale: 100_000_000) == number(expected.shares) && actual.note == expected.note
                    && actual.exDate == date(expected.exDate) && actual.units.count == expectedUnits.count && matchesUnits,
                "Schelhammer Capital Bank: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Schelhammer Capital Bank: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Schelhammer Capital Bank: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Schelhammer Capital Bank: Buchungsziel \(key)")
            }
            checks += 1
            compared += 1
        }
        let document = PortfolioDocument(securities: preview.securities, accounts: [account],
            portfolios: [depot], transactions: preview.transactions)
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
        try require(byID.count == preview.transactions.count && preview.transactions.allSatisfy { entry in
            guard let saved = byID[entry.id] else { return false }
            return saved.type == entry.type && saved.ownerId == entry.ownerId && saved.securityId == entry.securityId
                && saved.date == entry.date && number(saved.amount) == number(entry.amount)
                && number(saved.shares) == number(entry.shares) && saved.units == entry.units
                && saved.note == entry.note && saved.exDate == entry.exDate
        }, "Schelhammer Capital Bank: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 6,
        "Schelhammer Capital Bank: Vergleichsumfang der Originale")
    checks += 1

    for (name, before, after) in [
        ("Kauf01.txt", "Zu Lasten IBAN", "Zu Gunsten IBAN"),
        ("Kauf01.txt", "Registered Shares 1D o.N.", ""),
        ("Kauf02.txt", "Effektenprovision: -0,40 EUR", "Effektenprovision: -0,41 EUR"),
        ("Verkauf01.txt", "Schlusstag: 17.3.2025", "Schlusstag: 18.3.2025"),
        ("Dividende01.txt", "778,05 Stk", "778,95 Stk"),
        ("Dividende02.txt", "Ertrag: 0,2071 EUR", "Ertrag: 0,2071 USD"),
        ("Dividende03.txt", "Auslands-KESt: -19,77 EUR", "Auslands-KESt: -19,78 EUR"),
        ("Dividende03.txt", "Auslands-KESt: -19,77 EUR", "Auslands-KESt: -19,77 EUR\nAuslands-KESt: +19,77 EUR"),
        ("Dividende03.txt", "Geschäftsart: Ertrag", "Geschäftsart: Ertrag\nGeschäftsart: Ertrag"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Schelhammer Capital Bank: Mutationsgrundlage \(name)")
        let change = raw.range(of: before)!
        var mutated = raw
        mutated.replaceSubrange(change, with: after)
        let failed = parsePDFText(mutated, context: context)
        try require(failed.source == "Schelhammer Capital Bank" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Schelhammer Capital Bank: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Kauf01.txt")
    let invalidTarget = parsePDFText(buy, context: ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([invalidTarget, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Schelhammer Capital Bank: EUR-Konto und Depot für Handel")
    checks += 1
    let existing = Security(id: "schelhammer-existing", name: "Existing", currency: "EUR", isin: "IE00BYPHT736")
    let reused = parsePDFText(buy.replacingOccurrences(of: "\n", with: "\r\n"),
        context: ImportContext(accountId: account.id, portfolioId: depot.id, existingSecurities: [existing], accountCurrency: "EUR"))
    try require(reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions.count == 2
            && reused.transactions.allSatisfy { $0.securityId == existing.id },
        "Schelhammer Capital Bank: CRLF und Wiederverwendung vorhandener EUR-Wertpapiere")
    let foreign = Security(id: existing.id, name: existing.name, currency: "USD", isin: existing.isin)
    let mismatched = parsePDFText(buy,
        context: ImportContext(accountId: account.id, portfolioId: depot.id, existingSecurities: [foreign], accountCurrency: "EUR"))
    try require(mismatched.errors.count == 1 && mismatched.transactions.isEmpty && mismatched.securities.isEmpty,
        "Schelhammer Capital Bank: abweichende Wertpapierwährung sperrt den Beleg")
    checks += 2
    let bad = try input("Dividende03.txt").replacingOccurrences(of: "0,-- EUR", with: "0,01 EUR")
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Ertrag.pdf", text: bad),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Ertrag.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Schelhammer Capital Bank: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct SchelhammerCapitalBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.schelhammercapitalbank"
  static func run() async throws -> Int { try runSchelhammerCapitalBankChecks() }
}
