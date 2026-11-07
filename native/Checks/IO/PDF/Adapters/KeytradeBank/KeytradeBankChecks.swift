import Foundation
import PortfolioCore
import PortfolioIO

private enum KeytradeCheckError: Error {
    case missingOriginal
}

func runKeytradeBankChecks() throws -> Int {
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
        .appendingPathComponent("reference/keytradebank")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let locale = Locale(identifier: "en_US_POSIX")
    func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
    }
    func date(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }

    let fixtureNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .filter { $0.hasSuffix(".txt") && !$0.hasPrefix("synthetic-") }
    try require(fixtureNames.count == 21 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "Keytrade Bank: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    for fixture in original.cases {
        guard let currency = fixture.transactions.first?.currency else {
            throw KeytradeCheckError.missingOriginal
        }
        let account = Account(id: "keytrade-cash", name: currency, currency: currency)
        let depot = Portfolio(id: "keytrade-depot", name: "Depot", referenceAccountId: account.id)
        let context = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: currency)
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Keytrade Bank" && fixture.errors.isEmpty,
            "Keytrade Bank: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Keytrade Bank: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "Keytrade Bank: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
                "Keytrade Bank: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Keytrade Bank: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Keytrade Bank: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Keytrade Bank: Buchungsziel \(key)")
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
        }, "Keytrade Bank: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 21,
        "Keytrade Bank: Vergleichsumfang der Originale")
    checks += 1

    let account = Account(id: "keytrade-eur", name: "EUR", currency: "EUR")
    let context = ImportContext(accountId: account.id, portfolioId: "keytrade-depot", accountCurrency: account.currency)
    let dollar = ImportContext(accountId: "keytrade-usd", portfolioId: "keytrade-depot", accountCurrency: "USD")
    for (name, before, after, target) in [
        ("Kauf01.txt", "Bruttobetrag 1.979,44 EUR", "Bruttobetrag 1.979,45 EUR", context),
        ("Achat04.txt", "05/P11/2020L11:25:43", "05/P11/2020L11:25:44", context),
        ("Verkoop02.txt", "20,03 EURMakelaarsloon", "20,04 EURMakelaarsloon", context),
        ("Verkoop01.txt", "5.109,45 USD", "5.109,46 USD", dollar),
        ("Kauf04.txt", "849,47 EUR", "849,48 EUR", dollar),
        ("Dividende03.txt", "Betrag: 1,01 EUR", "Betrag: 1,02 EUR", dollar),
        ("Dividende05.txt", "L 30,00% - 14,40 EUR", "L 30,00% - 14,41 EUR", context),
        ("Dividende06.txt", "12,57 USD + 11,83 EUR", "12,56 USD + 11,83 EUR", dollar),
        ("Dividende06.txt", "Belastbare basis + 11,83 EUR", "Belastbare basis + 11,82 EUR", dollar),
        ("Vente02.txt", "887,36 EUR EUR", "887,36 EUR USD", context),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Keytrade Bank: Mutationsgrundlage \(name)")
        let failed = parsePDFText(raw.replacingOccurrences(of: before, with: after), context: target)
        try require(failed.source == "Keytrade Bank" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Keytrade Bank: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Kauf01.txt")
    let usdBuy = try input("Kauf04.txt")
    let failed = parsePDFText(usdBuy, context: context)
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([failed, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Keytrade Bank: Konto passend zur Abrechnungswährung und Depot für Kauf")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "usd", filename: "USD.pdf", text: usdBuy),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "usd"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("USD.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Keytrade Bank: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct KeytradeBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.keytradebank"
  static func run() async throws -> Int { try runKeytradeBankChecks() }
}
