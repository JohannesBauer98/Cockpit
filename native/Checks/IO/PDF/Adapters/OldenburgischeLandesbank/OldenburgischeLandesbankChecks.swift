import Foundation
import PortfolioCore
import PortfolioIO

func runOldenburgischeLandesbankChecks() throws -> Int {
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
                let isin: String?
            }
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/oldenburgischelandesbankag")
    func input(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
    }
    func oracle(_ name: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    let original = try oracle("original.pp-0.90.0.json")
    let synthetic = try oracle("synthetic.pp-0.90.0.json")
    let account = Account(id: "dz-cash", name: "EUR", currency: "EUR")
    let depot = Portfolio(id: "dz-depot", name: "Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: account.currency)
    let locale = Locale(identifier: "en_US_POSIX")
    func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
        value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
    }
    func date(_ value: String?) -> String? {
        value.map { $0.count == 16 ? $0 + ":00" : $0 }
    }

    let guarded = [
        "Dividende01.txt": "widersprechen dem Bruttobetrag",
        "Fusion01.txt": "Kapitalmaßnahme",
        "Kauf01.txt": "widersprechen dem Kurswert",
        "Kauf02.txt": "Kontobetrag",
        "Kauf03.txt": "Kontobetrag",
        "StornoDividende01.txt": "Stornierung",
        "StornoKauf01.txt": "Stornierung",
    ]
    let fixtureNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .filter { $0.hasSuffix(".txt") && !$0.hasPrefix("synthetic-") }
    try require(fixtureNames.count == 21 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "Oldenburgische Landesbank: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    var derived = 0
    for fixture in original.cases + synthetic.cases {
        let preview = parsePDFText(try input(fixture.file), context: context)
        try require(preview.source == "Oldenburgische Landesbank" && fixture.errors.isEmpty,
            "Oldenburgische Landesbank: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        if let reason = guarded[fixture.file] {
            try require(preview.errors.count == 1 && preview.errors[0].contains(reason)
                    && preview.transactions.isEmpty && preview.securities.isEmpty
                    && (!(fixture.file == "Fusion01.txt" || fixture.file.hasPrefix("Storno"))
                        || (fixture.transactions.count == 1 && fixture.transactions[0].failure != nil)),
                "Oldenburgische Landesbank: atomare Schutzgrenze \(fixture.file): \(preview.errors)")
            checks += 1
            continue
        }

        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let actualSkips = preview.skippedItems ?? []
        try require(actualSkips.count == fixture.skippedItems.count
                && zip(actualSkips, fixture.skippedItems).allSatisfy {
                    $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                        && $0.isin == $1.isin && number($0.amount, scale: 100) == number($1.amount)
                        && number($0.shares, scale: 100_000_000) == number($1.shares)
                }, "Oldenburgische Landesbank: nicht buchende Posten \(fixture.file)")
        checks += 1
        try require(preview.errors.isEmpty && preview.warnings.isEmpty == fixture.skippedItems.isEmpty
                && primary.count == fixture.transactions.count,
            "Oldenburgische Landesbank: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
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
                "Oldenburgische Landesbank: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "Oldenburgische Landesbank: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "Oldenburgische Landesbank: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "Oldenburgische Landesbank: Buchungsziel \(key)")
            }
            checks += 1
            if fixture.file.hasPrefix("synthetic-") { derived += 1 } else { compared += 1 }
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
        }, "Oldenburgische Landesbank: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 19 && derived == 4,
        "Oldenburgische Landesbank: Vergleichsumfang der Originale und abgeleiteten Belege")
    checks += 1

    for (name, before, after) in [
        ("synthetic-kauf01-abgestimmt.txt", "44,5000 EUR", "45,5000 EUR"),
        ("Kauf05.txt", "1,13440", "1,14440"),
        ("Verkauf03.txt", "Summe Steuern 264,94", "Summe Steuern 264,93"),
        ("Dividende02.txt", "1,05550", "1,06550"),
        ("Dividende04.txt", "Solidaritätszuschlag 0,07", "Solidaritätszuschlag 0,08"),
        ("Vorabpauschale01.txt", "Summe Steuern 8,81", "Summe Steuern 8,82"),
        ("Kontoauszug02.txt", "100,00- ", "100,01- "),
        ("Kontoauszug03.txt", "31,73+ ", "31,74+ "),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "Oldenburgische Landesbank: Mutationsgrundlage \(name)")
        let failed = parsePDFText(raw.replacingOccurrences(of: before, with: after), context: context)
        try require(failed.source == "Oldenburgische Landesbank" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "Oldenburgische Landesbank: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Kauf04.txt")
    let invalidTarget = parsePDFText(buy, context: ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([invalidTarget, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "Oldenburgische Landesbank: EUR-Konto und Depot für Handel")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "blocked", filename: "Fusion.pdf", text: try input("Fusion01.txt")),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "blocked"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Fusion.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "Oldenburgische Landesbank: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct OldenburgischeLandesbankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.oldenburgischelandesbank"
  static func run() async throws -> Int { try runOldenburgischeLandesbankChecks() }
}
