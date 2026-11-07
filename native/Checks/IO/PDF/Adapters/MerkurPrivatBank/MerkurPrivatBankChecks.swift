import Foundation
import PortfolioCore
import PortfolioIO

func runMerkurPrivatBankChecks() throws -> Int {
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
        .appendingPathComponent("reference/merkurprivatbank")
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
        "Merkur Privatbank: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    for fixture in original.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Merkur Privatbank" && fixture.errors.isEmpty,
            "Merkur Privatbank: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Merkur Privatbank: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty && primary.count == fixture.transactions.count,
            "Merkur Privatbank: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
                "Merkur Privatbank: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Merkur Privatbank: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Merkur Privatbank: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Merkur Privatbank: Buchungsziel \(key)")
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
        }, "Merkur Privatbank: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 14,
        "Merkur Privatbank: Vergleichsumfang der Originale")
    checks += 1

    for (name, before, after) in [
        ("Kauf01.txt", "10.002,50- EUR", "10.002,51- EUR"),
        ("Kauf02.txt", "79,644 EUR", "79,643 EUR"),
        ("Verkauf02.txt", "3.240,05- EUR", "3.240,06- EUR"),
        ("Dividende02.txt", "137,18- EUR", "137,19- EUR"),
        ("Dividende03.txt", "1,1802", "1,2802"),
        ("Vorabpauschale01.txt", "437,75- EUR", "437,76- EUR"),
        ("Kontoauszug01.txt", "FESTGELDANLAGE PN:818", "UNBEKANNTER UMSATZ PN:818"),
        ("Kontoauszug02.txt", "25.000,00 H", "25.000,01 H"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Merkur Privatbank: Mutationsgrundlage \(name)")
        let change = raw.range(of: before)!
        var mutated = raw
        mutated.replaceSubrange(change, with: after)
        let failed = parsePDFText(mutated, context: context)
        try require(failed.source == "Merkur Privatbank" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Merkur Privatbank: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Kauf01.txt")
    let invalidTarget = parsePDFText(buy, context: ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([invalidTarget, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Merkur Privatbank: EUR-Konto und Depot für Handel")
    checks += 1
    let bad = try input("Kontoauszug01.txt").replacingOccurrences(of: "DAUERAUFTRAG PN:3000", with: "UNKLAR PN:3000")
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Auszug.pdf", text: bad),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Auszug.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Merkur Privatbank: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct MerkurPrivatBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.merkurprivatbank"
  static func run() async throws -> Int { try runMerkurPrivatBankChecks() }
}
