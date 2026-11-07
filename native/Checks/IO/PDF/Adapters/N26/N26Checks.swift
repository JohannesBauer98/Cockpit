import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runN26Checks() throws -> Int {
    struct Golden: Decodable {
        struct Case: Decodable {
            struct Entry: Decodable {
                var type: String; var date: String; var currency: String; var amount: String
                var shares: String; var fees: String; var taxes: String; var note: String?
                var units: [Unit]
                struct Unit: Decodable { var type: String; var amount: String; var currency: String }
            }
            var file: String; var transactions: [Entry]; var errors: [String]
        }
        var cases: [Case]
    }
    let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: ReferenceCase.resolve("reference/n26.pp-0.90.0.json")))
    let context = ImportContext(accountId: "n26", baseCurrency: "EUR", accountCurrency: "EUR")
    func cents(_ value: String) -> String {
        NSDecimalNumber(decimal: Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! * 100).stringValue
    }
    var count = 0
    for sample in golden.cases {
        let text = try String(contentsOf: ReferenceCase.resolve("reference/n26/" + sample.file), encoding: .utf8)
        let preview = parsePDFText(text, context: context)
        try require(preview.errors.isEmpty && sample.errors.isEmpty && preview.transactions.count == sample.transactions.count, "N26 transaction count \(sample.file): \(preview.errors)")
        count += 1
        for (actual, original) in zip(preview.transactions, sample.transactions) {
            let date = original.date.count == 16 ? original.date + ":00" : original.date
            let actualUnits = actual.units.map { "\($0.type)|\($0.currency)|\(cents($0.amount))" }.sorted()
            let originalUnits = original.units.map { "\($0.type)|\($0.currency)|\($0.amount)" }.sorted()
            try require(actual.type == original.type && actual.date == date && actual.currency == original.currency && cents(actual.amount) == original.amount && actualUnits == originalUnits && actual.shares == "0" && actual.note == original.note, "PP N26 transaction \(sample.file) \(original.type)")
            count += 1
        }
    }
    let unsupported = parsePDFText("Kontoauszug\nN26 Bank AG | Voltairestraße 8, 10179 Berlin, Deutschland\nZinsertrag 01.01.2025 +1,00€", context: context)
    try require(!unsupported.errors.isEmpty, "N26 missing interest breakdown is rejected")
    count += 1
    let example = try String(contentsOf: ReferenceCase.resolve("reference/n26/Kontoauszug01.txt"), encoding: .utf8)
    let inconsistent = parsePDFText(example.replacingOccurrences(of: "Gesamt -66,50€", with: "Gesamt -66,51€"), context: context)
    try require(!inconsistent.errors.isEmpty, "N26 inconsistent tax total is rejected")
    let foreign = parsePDFText("Kontoauszug\nN26 Bank AG | Voltairestraße 8, 10179 Berlin, Deutschland\nTransfer 01.01.2025 +10,00$", context: context)
    try require(!foreign.errors.isEmpty, "N26 foreign currency is not silently dropped")
    let impostor = parsePDFText("Kontoauszug\nUnbekannte Bank\nTransfer 01.01.2025 +10,00€", context: context)
    try require(!impostor.errors.isEmpty, "N26 issuer detection requires bank identity")
    let mixed = parsePDFText(example + "\nTransfer 01.01.2025 +10,00 USD\n", context: context)
    try require(!mixed.errors.isEmpty, "N26 mixed EUR and USD entries are rejected")
    let impersonator = parsePDFText("Kontoauszug\nAndere Bank\nN26 Bank AG 01.01.2025 +10,00€\n", context: context)
    try require(!impersonator.errors.isEmpty && impersonator.transactions.isEmpty, "N26 counterparty does not identify issuer")
    let mismatchedGross = parsePDFText(example.replacingOccurrences(of: "Gesamt +252,16€", with: "Gesamt +252,17€"), context: context)
    try require(!mismatchedGross.errors.isEmpty, "N26 interest total must match gross")
    let mismatchedEntry = parsePDFText(example.replacingOccurrences(of: "Zinsertrag 01.06.2024 +252,16€", with: "Zinsertrag 01.06.2024 +252,17€"), context: context)
    try require(!mismatchedEntry.errors.isEmpty, "N26 posted interest must match breakdown")
    let mismatchedDate = parsePDFText(example.replacingOccurrences(of: "Zinsertrag 01.06.2024 +252,16€", with: "Zinsertrag 02.06.2024 +252,16€"), context: context)
    try require(!mismatchedDate.errors.isEmpty, "N26 interest date must match breakdown")
    count += 8
    return count
}

struct N26CheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.n26"
  static func run() async throws -> Int { try runN26Checks() }
}
