import Foundation
import PortfolioCore
import PortfolioIO

func runDirectaSimChecks() throws -> Int {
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
        .appendingPathComponent("reference/directasim")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let account = Account(id: "directa-eur", name: "EUR", currency: "EUR")
    let depot = Portfolio(id: "directa-depot", name: "Depot", referenceAccountId: account.id)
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
    try require(fixtureNames.count == 5 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "Directa SIM: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    for fixture in original.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Directa SIM" && fixture.errors.isEmpty,
            "Directa SIM: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Directa SIM: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "Directa SIM: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
                "Directa SIM: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Directa SIM: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Directa SIM: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Directa SIM: Buchungsziel \(key)")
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
        }, "Directa SIM: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 5,
        "Directa SIM: Vergleichsumfang der Originale")
    checks += 1

    for (name, before, after) in [
        ("Buy01.txt", "Tipo di Operazione: Acquisto", "Tipo di Operazione: Vendita"),
        ("Buy01.txt", "eseguito per: 29", "eseguito per: 28"),
        ("Buy02.txt", "1.502,08", "1.502,09"),
        ("Buy03.txt", "Ritenuta:", "Ritenuta: 1,00"),
        ("Buy04.txt", "1,06470", "1,06475"),
        ("Buy04.txt", "778,7700", "778,7800"),
        ("Buy04.txt", "USD              Euro", "CAD              Euro"),
        ("Sell01.txt", "Capital Gain *", "Capital Gain *    +"),
        ("Sell01.txt", "10.910,19", "10.910,20"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Directa SIM: Mutationsgrundlage \(name)")
        let change = raw.range(of: before)!
        var mutated = raw
        mutated.replaceSubrange(change, with: after)
        let failed = parsePDFText(mutated, context: context)
        try require(failed.source == "Directa SIM" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Directa SIM: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Buy01.txt")
    let invalidTarget = parsePDFText(buy, context: ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([invalidTarget, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Directa SIM: EUR-Konto und Depot für Handel")
    checks += 1
    let fx = try input("Buy04.txt")
    let eurReference = try oracle("existing-eur.pp-0.90.0.json").cases[0].transactions[0]
    let existing = Security(id: "directa-existing", name: "Existing reference security", currency: "EUR", isin: "US2270461096")
    let reused = parsePDFText(fx.replacingOccurrences(of: "\n", with: "\r\n"),
        context: ImportContext(accountId: account.id, portfolioId: depot.id, existingSecurities: [existing], accountCurrency: "EUR"))
    let existingTrade = reused.transactions.first { $0.ownerType == "portfolio" }
    try require(reused.errors.isEmpty && reused.warnings.isEmpty && reused.securities.isEmpty && reused.transactions.count == 2
            && reused.transactions.allSatisfy { $0.securityId == existing.id } && eurReference.failure == nil
            && eurReference.securityCurrency == existing.currency && eurReference.securityName == existing.name
            && eurReference.type == existingTrade?.type && date(eurReference.date) == existingTrade?.date
            && number(eurReference.amount) == number(existingTrade?.amount, scale: 100)
            && number(eurReference.shares) == number(existingTrade?.shares, scale: 100_000_000)
            && eurReference.note == existingTrade?.note && existingTrade?.units.count == eurReference.units.count
            && zip(existingTrade?.units ?? [], eurReference.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && number($0.amount, scale: 100) == number($1.amount)
                    && $0.forexCurrency == $1.forexCurrency && $0.forexAmount == $1.forexAmount && $0.exchangeRate == $1.exchangeRate
            },
        "Directa SIM: PP-Übereinstimmung mit vorhandener EUR-Wertpapierkennung und CRLF")
    let foreign = Security(id: existing.id, name: existing.name, currency: "CAD", isin: existing.isin)
    let mismatched = parsePDFText(fx,
        context: ImportContext(accountId: account.id, portfolioId: depot.id, existingSecurities: [foreign], accountCurrency: "EUR"))
    try require(mismatched.errors.count == 1 && mismatched.transactions.isEmpty && mismatched.securities.isEmpty,
        "Directa SIM: abweichende Wertpapierwährung sperrt den Beleg")
    checks += 2
    let bad = try input("Sell01.txt").replacingOccurrences(of: "10.910,19", with: "10.910,20")
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Verkauf.pdf", text: bad),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Verkauf.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Directa SIM: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct DirectaSimCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.directasim"
  static func run() async throws -> Int { try runDirectaSimChecks() }
}
