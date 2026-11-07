import Foundation
import PortfolioCore
import PortfolioIO

func runABNAMROChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Row: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let amount: String
                }
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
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
        .appendingPathComponent("reference/abnamrogroup")
    func read(_ file: String) throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: directory.appendingPathComponent(file)))
    }
    func text(_ file: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
    }
    let original = try read("original.pp-0.90.0.json")
    let synthetic = try read("synthetic-before-tax-page.pp-0.90.0.json")
    let account = Account(id: "moneyou", name: "EUR-Tagesgeld", currency: "EUR")
    let context = ImportContext(accountId: account.id, accountCurrency: account.currency)
    let locale = Locale(identifier: "en_US_POSIX")
    func value(_ amount: String, factor: Decimal = 1) -> Decimal? {
        Decimal(string: amount, locale: locale).map { $0 * factor }
    }

    try require(
        original.cases.map(\.file) == ["Kontoauszug01.txt", "Kontoauszug02.txt", "Kontoauszug03.txt"]
            && synthetic.cases.map(\.file) == ["synthetic-before-tax-page.txt"],
        "ABN AMRO: Originalinventar und getrennte Teilreferenz")
    var count = 1
    var originals = 0
    var derived = 0
    for fixture in original.cases + synthetic.cases {
        let preview = try parsePDFText(text(fixture.file), context: context)
        if fixture.file == "Kontoauszug02.txt" {
            let interest = fixture.transactions.last
            try require(
                fixture.errors.isEmpty && interest?.type == "INTEREST"
                    && interest?.amount == "19897" && interest?.units.map(\.amount) == ["4974", "273"]
                    && interest?.units.map(\.type) == ["TAX", "TAX"]
                    && preview.errors.count == 1 && preview.errors[0].contains("Auszugssaldo")
                    && preview.transactions.isEmpty && preview.securities.isEmpty,
                "ABN AMRO: Originalzins 198,97 EUR mit 52,47 EUR Steuer würde Saldo um 52,47 EUR überhöhen: \(preview.errors)")
            count += 1
            continue
        }
        try require(
            preview.source == "ABN AMRO Group / MoneYou" && fixture.errors.isEmpty && preview.errors.isEmpty
                && preview.warnings.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == fixture.transactions.count,
            "ABN AMRO: Anzahl und Belegtyp \(fixture.file): \(preview.errors)")
        count += 1
        for (entry, expected) in zip(preview.transactions, fixture.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            try require(
                expected.failure == nil && entry.type == expected.type && entry.date == date
                    && entry.currency == expected.currency && value(entry.amount, factor: 100) == value(expected.amount)
                    && entry.shares == expected.shares && entry.note == expected.note
                    && entry.ownerType == "account" && entry.ownerId == account.id && entry.securityId == nil
                    && entry.units.isEmpty && expected.units.isEmpty && entry.crossEntryId == nil,
                "ABN AMRO: Originalbuchung, Valuta und Reihenfolge \(fixture.file)")
            count += 1
        }
        if fixture.file.hasPrefix("synthetic") { derived += preview.transactions.count }
        else { originals += preview.transactions.count }
        let document = PortfolioDocument(accounts: [account], transactions: preview.transactions)
        let parsed = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: parsed.transactions.map { ($0.id, $0) })
        try require(
            byID.count == preview.transactions.count && preview.transactions.allSatisfy { before in
                guard let after = byID[before.id] else { return false }
                return before.date == after.date && before.type == after.type
                    && before.ownerId == after.ownerId && value(before.amount) == value(after.amount)
            }, "ABN AMRO: XML-Rundlauf \(fixture.file)")
        count += 1
    }
    try require(originals == 8 && derived == 22, "ABN AMRO: vollständig geprüfte Buchungen")
    count += 1
    let good = try text("Kontoauszug01.txt")
    let badTax = try text("Kontoauszug02.txt")
    for (before, after) in [
        ("0002", "0003"),
        ("Saldo 100,00", "Saldo 100,01"),
        ("Zahlungseingang 2.900,00", "Zahlungseingang 2.900,01"),
        ("Zahlungsausgang 2.000,00", "Unbekannt 2.000,00"),
        ("24.10.2011 19.10.2011 12030000-001", "24.10.2011 99.10.2011 12030000-001"),
    ] {
        try require(good.contains(before), "ABN AMRO: Mutationsgrundlage \(before)")
        let rejected = parsePDFText(good.replacingOccurrences(of: before, with: after), context: context)
        try require(rejected.errors.count == 1 && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "ABN AMRO: Widerspruch sperrt den gesamten Auszug")
        count += 2
    }
    let wrongCurrency = parsePDFText(good, context: ImportContext(accountId: account.id, accountCurrency: "CHF"))
    try require(wrongCurrency.errors.count == 1 && wrongCurrency.transactions.isEmpty, "ABN AMRO: Zielkonto in EUR")
    count += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "good", filename: "Gültig.pdf", text: good),
        PDFImportInput(id: "tax", filename: "Steuer.pdf", text: badTax),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["good", "tax"])
    let selected = assembleImportBatch(batch, including: ["good"])
    try require(
        both.preview.errors.count == 1 && both.preview.errors[0].hasPrefix("Steuer.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 7
            && Set(selected.transactionFileIds.values) == ["good"],
        "ABN AMRO: Gültiger Auszug nach ausdrücklicher Abwahl importierbar")
    return count + 1
}

struct ABNAMROCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.abnamro"
  static func run() async throws -> Int { try runABNAMROChecks() }
}
