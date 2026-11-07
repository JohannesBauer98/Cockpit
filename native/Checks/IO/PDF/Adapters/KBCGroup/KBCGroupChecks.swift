import Foundation
import PortfolioCore
import PortfolioIO

func runKBCGroupChecks() throws -> Int {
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
        .appendingPathComponent("reference/kbcgroupnv")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let synthetic = try oracle("synthetic.pp-0.90.0.json")
    let eur = Account(id: "kbc-eur", name: "EUR", currency: "EUR")
    let usd = Account(id: "kbc-usd", name: "USD", currency: "USD")
    let accounts = [eur, usd]
    let depot = Portfolio(id: "kbc-depot", name: "Depot", referenceAccountId: eur.id)
    let context = ImportContext(accountId: eur.id, portfolioId: depot.id, accountCurrency: eur.currency,
        currencyAccountIds: [usd.currency: usd.id])
    let locale = Locale(identifier: "en_US_POSIX")
    func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
    }
    func date(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }

    let fixtureNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .filter { $0.hasSuffix(".txt") && !$0.hasPrefix("synthetic-") }
    try require(fixtureNames.count == 15 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "KBC Group: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    var derived = 0
    for fixture in original.cases + synthetic.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "KBC Group" && fixture.errors.isEmpty,
            "KBC Group: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        if fixture.file == "Rekeninguittreksel03.txt" {
            try require(preview.errors.count == 1 && preview.errors[0].contains("Fremdwährungsbruttowert")
                    && preview.transactions.isEmpty && preview.securities.isEmpty
                    && fixture.transactions.count == 3 && fixture.transactions.first?.units.last?.forexAmount == "6491822",
                "KBC Group: Abweichender FX-Bruttowert sperrt auch die EUR-Teilbuchungen \(preview.errors)")
            checks += 1
            continue
        }
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "KBC Group: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "KBC Group: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
            let account = actual.currency == "EUR" ? eur : usd
            try require(expected.failure == nil && actual.type == expected.type && actual.date == date(expected.date)
                    && actual.currency == expected.currency && number(actual.amount, scale: 100) == number(expected.amount)
                    && number(actual.shares, scale: 100_000_000) == number(expected.shares) && actual.note == expected.note
                    && actual.exDate == date(expected.exDate) && actual.units.count == expectedUnits.count && matchesUnits,
                "KBC Group: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "KBC Group: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "KBC Group: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "KBC Group: Buchungsziel \(key)")
            }
            checks += 1
            if fixture.file.hasPrefix("synthetic-") { derived += 1 } else { compared += 1 }
        }
        let document = PortfolioDocument(securities: preview.securities, accounts: accounts,
            portfolios: [depot], transactions: preview.transactions)
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
        try require(byID.count == preview.transactions.count && preview.transactions.allSatisfy { entry in
            guard let saved = byID[entry.id] else { return false }
            return saved.type == entry.type && saved.ownerId == entry.ownerId && saved.securityId == entry.securityId
                && saved.date == entry.date && number(saved.amount) == number(entry.amount)
                && number(saved.shares) == number(entry.shares) && saved.units == entry.units
                && saved.note == entry.note && saved.exDate == entry.exDate
        }, "KBC Group: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 24 && derived == 2,
        "KBC Group: Vergleichsumfang der Originale")
    checks += 1

    for (name, before, after) in [
        ("Aankoop01.txt", "Netto debit -868,50", "Netto debit -868,51"),
        ("Dividende05.txt", "1 EUR = 1,172292 USD", "1 EUR = 1,192292 USD"),
        ("Dividende05.txt", "pd 2026-05-29", "pd 2026-05-28"),
        ("MultiblerAankoopVerkoop01.txt", "aan 91,68%", "aan 91,69%"),
        ("MultiblerAankoopVerkoop02.txt", "Netto credit 1.538,22 USD", "Netto credit 1.538,23 USD"),
        ("Rekeninguittreksel01.txt", "125.824,15 EUR", "125.824,16 EUR"),
        ("Rekeninguittreksel05.txt", "Bewaarloon", "Unbekannter Umsatz"),
        ("Rekeninguittreksel06.txt", "Nieuw Saldo 4,32", "Nieuw Saldo 4,33"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "KBC Group: Mutationsgrundlage \(name)")
        let failed = parsePDFText(raw.replacingOccurrences(of: before, with: after), context: context)
        try require(failed.source == "KBC Group" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "KBC Group: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Aankoop01.txt")
    let mixed = try input("MultiblerAankoopVerkoop02.txt")
    let missingCurrency = ImportContext(accountId: eur.id, portfolioId: depot.id, accountCurrency: "EUR")
    let sameAccount = ImportContext(accountId: eur.id, portfolioId: depot.id, accountCurrency: "EUR",
        currencyAccountIds: ["USD": eur.id])
    let duplicatedMapping = ImportContext(accountId: eur.id, portfolioId: depot.id,
        currencyAccountIds: ["EUR": eur.id, "USD": eur.id])
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: eur.id, accountCurrency: "EUR"))
    let rejected = [parsePDFText(mixed, context: missingCurrency), parsePDFText(mixed, context: sameAccount),
        parsePDFText(mixed, context: duplicatedMapping), missingDepot]
    try require(rejected.allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "KBC Group: getrennte Währungskonten und Depot für Handel")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Auszug.pdf", text: try input("Rekeninguittreksel03.txt")),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Auszug.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "KBC Group: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct KBCGroupCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.kbcgroup"
  static func run() async throws -> Int { try runKBCGroupChecks() }
}
