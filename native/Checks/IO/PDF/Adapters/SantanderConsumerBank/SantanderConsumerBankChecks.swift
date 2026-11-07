import Foundation
import PortfolioCore
import PortfolioIO

func runSantanderConsumerBankChecks() throws -> Int {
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
        .appendingPathComponent("reference/santanderconsumerbank")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let account = Account(id: "santander-eur", name: "EUR", currency: "EUR")
    let depot = Portfolio(id: "santander-depot", name: "Depot", referenceAccountId: account.id)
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
    try require(fixtureNames.count == 12 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "Santander Consumer Bank: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    for fixture in original.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Santander Consumer Bank" && fixture.errors.isEmpty,
            "Santander Consumer Bank: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Santander Consumer Bank: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "Santander Consumer Bank: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
                "Santander Consumer Bank: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Santander Consumer Bank: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Santander Consumer Bank: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Santander Consumer Bank: Buchungsziel \(key)")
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
        }, "Santander Consumer Bank: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 41,
        "Santander Consumer Bank: Vergleichsumfang der Originale")
    checks += 1

    for (name, before, after) in [
        ("Kauf01.txt", "Kurswert 317,96", "Kurswert 317,97"),
        ("Kauf02.txt", "Namensaktien 0,60", "Namensaktien 0,61"),
        ("Dividende01.txt", "1,2137", "1,2237"),
        ("Dividende04.txt", "5,59- EUR", "5,58- EUR"),
        ("Kontoauszug01.txt", "-1,66 37,98 Kapitalertragsteuer", "-1,66 37,98 Unbekannter Umsatz"),
        ("Kontoauszug03.txt", "40,08      ZWISCHENSALDO", "40,09      ZWISCHENSALDO"),
        ("Kontoauszug04.txt", "30.07. 0,01 Habenzinsen", "99.07. 0,01 Habenzinsen"),
        ("Kontoauszug05.txt", "38.000,00 38.263,22", "38.000,01 38.263,22"),
        ("Kontoauszug06.txt", "31.775,89 € 31.777,95", "31.775,90 € 31.777,95"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Santander Consumer Bank: Mutationsgrundlage \(name)")
        let failed = parsePDFText(raw.replacingOccurrences(of: before, with: after), context: context)
        try require(failed.source == "Santander Consumer Bank" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Santander Consumer Bank: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    var accountMismatch = try input("Kontoauszug03.txt")
    if let bic = accountMismatch.range(of: "BIC: SCFBDE3 3") {
        accountMismatch.replaceSubrange(bic, with: "BIC: TESTDE00")
    }
    let conflictingAccount = parsePDFText(accountMismatch, context: context)
    try require(conflictingAccount.errors.count == 1 && conflictingAccount.errors[0].contains("Kontodaten")
            && conflictingAccount.transactions.isEmpty && conflictingAccount.securities.isEmpty,
        "Santander Consumer Bank: jede Auszugsseite muss zum selben Konto gehören")
    checks += 1
    let buy = try input("Kauf01.txt")
    let bad = try input("Kontoauszug01.txt").replacingOccurrences(of: "37,98 Kapitalertragsteuer", with: "37,99 Kapitalertragsteuer")
    let invalidTarget = parsePDFText(buy, context: ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([invalidTarget, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Santander Consumer Bank: EUR-Konto und Depot für Handel")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Auszug.pdf", text: bad),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Auszug.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Santander Consumer Bank: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct SantanderConsumerBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.santanderconsumerbank"
  static func run() async throws -> Int { try runSantanderConsumerBankChecks() }
}
