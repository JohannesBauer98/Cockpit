import Foundation
import PortfolioCore
import PortfolioIO

func runDZBankGroupChecks() throws -> Int {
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
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/dzbankgruppe")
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
        "Aktiensplit01.txt": "Kapitalmaßnahme",
        "Kauf05.txt": "Kurswert",
        "Umsatzuebersicht17.txt": "Depotübersicht",
    ]
    let fixtureNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .filter { $0.hasSuffix(".txt") && !$0.hasPrefix("synthetic-") }
    try require(fixtureNames.count == 42 && Set(original.cases.map(\.file)) == Set(fixtureNames),
        "DZ Bank Gruppe: vollständiger PP-Belegkorpus")
    var checks = 1
    var compared = 0
    var derived = 0
    var detachedZeroTaxes = 0
    for fixture in original.cases + synthetic.cases {
        let separateRefund = ["Verkauf01.txt", "Verkauf04.txt"].contains(fixture.file)
        let counterpart = Account(id: "dz-refund", name: "Tax refund", currency: "EUR")
        var target = context
        if separateRefund { target.pdfTransferAccount = counterpart }
        let preview = parsePDFText(try input(fixture.file), context: target)
        try require(preview.source == "DZ Bank Gruppe" && fixture.errors.isEmpty,
            "DZ Bank Gruppe: Erkennung \(fixture.file) \(preview.source): \(preview.errors)")
        checks += 1
        if let reason = guarded[fixture.file] {
            try require(preview.errors.count == 1 && preview.errors[0].contains(reason)
                    && preview.transactions.isEmpty && preview.securities.isEmpty
                    && (fixture.file != "Aktiensplit01.txt" || fixture.transactions.first?.failure != nil),
                "DZ Bank Gruppe: atomare Schutzgrenze \(fixture.file): \(preview.errors)")
            checks += 1
            continue
        }

        let primary = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && (separateRefund ? !preview.warnings.isEmpty : preview.warnings.isEmpty)
                && (preview.skippedItems ?? []).isEmpty
                && primary.count == fixture.transactions.count,
            "DZ Bank Gruppe: Buchungszahl \(fixture.file) \(primary.count)/\(fixture.transactions.count): \(preview.errors)")
        checks += 1
        for (index, entries) in zip(primary, fixture.transactions).enumerated() {
            let (actual, expected) = entries
            let security = preview.securities.first { $0.id == actual.securityId }
            // In three statements, PP also attaches a later EUR 0 distribution tax to an earlier trade.
            let expectedUnits = expected.units.filter {
                !(fixture.file.hasPrefix("Umsatzuebersicht") && ["BUY", "SELL"].contains(expected.type)
                    && $0.type == "TAX" && $0.amount == "0")
            }
            detachedZeroTaxes += expected.units.count - expectedUnits.count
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
                "DZ Bank Gruppe: Datum, Beträge, Einheiten und Notiz \(key), Ist \(actual.type) \(actual.amount) \(actual.date) \(actual.units), Soll \(expected.type) \(expected.amount) \(expected.date) \(expected.units)")
            try require(security?.isin == expected.isin && security?.wkn == expected.wkn
                    && security?.name == expected.securityName && security?.currency == expected.securityCurrency,
                "DZ Bank Gruppe: Wertpapierdaten \(key), Ist \(security?.name ?? "-"), Soll \(expected.securityName ?? "-")")
            checks += 2
            if ["BUY", "SELL"].contains(actual.type) {
                let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == actual.crossEntryId }
                try require(actual.ownerId == depot.id && actual.crossEntryId != nil && cash.count == 1
                        && cash[0].ownerId == account.id && cash[0].type == actual.type && cash[0].amount == actual.amount
                        && cash[0].date == actual.date && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "DZ Bank Gruppe: Gegenbuchung \(key)")
            } else {
                let owner = actual.type.hasPrefix("DELIVERY") ? depot.id
                    : separateRefund && actual.type == "TAX_REFUND" ? counterpart.id : account.id
                try require(actual.ownerId == owner && actual.crossEntryId == nil, "DZ Bank Gruppe: Buchungsziel \(key)")
            }
            checks += 1
            if fixture.file.hasPrefix("synthetic-") { derived += 1 } else { compared += 1 }
        }
        if separateRefund {
            guard let refund = preview.transactions.first(where: { $0.type == "TAX_REFUND" }) else {
                throw CheckFailure(description: "DZ Bank missing separate refund")
            }
            try require(preview.linkedBookingIds(including: [refund.id]).count == 3,
                        "DZ Bank sale sides and the other account's refund are selected together")
            checks += 1
        }
        let document = PortfolioDocument(securities: preview.securities, accounts: separateRefund ? [account, counterpart] : [account],
            portfolios: [depot], transactions: preview.transactions)
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
        try require(byID.count == preview.transactions.count && preview.transactions.allSatisfy { entry in
            guard let saved = byID[entry.id] else { return false }
            return saved.type == entry.type && saved.ownerId == entry.ownerId && saved.securityId == entry.securityId
                && saved.date == entry.date && number(saved.amount) == number(entry.amount)
                && number(saved.shares) == number(entry.shares) && saved.units == entry.units
                && saved.note == entry.note && saved.exDate == entry.exDate
        }, "DZ Bank Gruppe: XML-Rundlauf \(fixture.file)")
        checks += 1
    }
    try require(compared == 117 && derived == 8 && detachedZeroTaxes == 3,
        "DZ Bank Gruppe: Vergleichsumfang und drei dokumentierte Nullsteuerabweichungen")
    checks += 1

    for counterpart in [Account?.none, Account(id: account.id, name: "Same account", currency: "EUR"),
                        Account(id: "dz-refund", name: "Wrong currency", currency: "USD"),
                        Account(id: "dz-refund", name: "Retired", currency: "EUR", retired: true)] {
        var target = context
        target.pdfTransferAccount = counterpart
        let rejected = parsePDFText(try input("Verkauf01.txt"), context: target)
        try require(!rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "DZ Bank split cash destinations require a separate active EUR account")
        checks += 1
    }

    for (name, before, after) in [
        ("Kauf01.txt", "Ausmachender Betrag 5.109,01", "Ausmachender Betrag 5.109,02"),
        ("Dividende07.txt", "141,4250", "140,4250"),
        ("Dividende06.txt", "(50,00 %)", "(60,00 %)"),
        ("Vorabpauschale01.txt", "Ausmachender Betrag 8,26", "Ausmachender Betrag 8,27"),
        ("Umsatzuebersicht02.txt", "15.09.2017 Kauf 2.125,00", "15.09.2017 Unbekannter Umsatz 2.125,00"),
        ("Umsatzuebersicht03.txt", "Ausschüttung *1 362,80", "Ausschüttung *1 362,81"),
        ("Umsatzuebersicht10.txt", "zugunsten Unterdepot 1345674217", "zugunsten Unterdepot 1345674216"),
        ("Umsatzuebersicht12.txt", "Kauf 150,00 0,00", "Kauf 151,00 0,00"),
        ("Umsatzuebersicht13.txt", "Auszahlung 198,99", "Auszahlung 199,99"),
        ("synthetic-union-ein-konto.txt", "DE00 XXXX XXXX XXXX XXXX XX\nBestand am 10.10.2025 71,413", "DE01 XXXX XXXX XXXX XXXX XX\nBestand am 10.10.2025 71,413"),
        ("Umschichtung01.txt", "19,468 45,88", "20,468 45,88"),
    ] {
        let raw = try input(name)
        try require(raw.contains(before), "DZ Bank Gruppe: Mutationsgrundlage \(name)")
        let failed = parsePDFText(raw.replacingOccurrences(of: before, with: after), context: context)
        try require(failed.source == "DZ Bank Gruppe" && failed.errors.count == 1
                && failed.transactions.isEmpty && failed.securities.isEmpty,
            "DZ Bank Gruppe: Widerspruch sperrt den vollständigen Beleg \(name)")
        checks += 2
    }
    let buy = try input("Kauf01.txt")
    let failed = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "USD"))
    let missingDepot = parsePDFText(buy, context: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try require([failed, missingDepot].allSatisfy { $0.errors.count == 1 && $0.transactions.isEmpty && $0.securities.isEmpty },
        "DZ Bank Gruppe: EUR-Konto und Depot für Kauf")
    checks += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "buy", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "split", filename: "Split.pdf", text: try input("Aktiensplit01.txt")),
    ], context: context)
    let combined = assembleImportBatch(batch, including: ["buy", "split"])
    let selected = assembleImportBatch(batch, including: ["buy"])
    try require(combined.preview.errors.count == 1 && combined.preview.errors[0].hasPrefix("Split.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
            && selected.preview.securities.count == 1,
        "DZ Bank Gruppe: gesperrter Beleg im Stapel und isolierte Auswahl")
    checks += 1
    return checks
}

struct DZBankGroupCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dzbankgroup"
  static func run() async throws -> Int { try runDZBankGroupChecks() }
}
