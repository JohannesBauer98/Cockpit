import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runXTBCSVChecks() throws -> Int {
    struct Golden: Decodable {
        struct Entry: Decodable {
            let type, date, currency, amount, shares: String
            let note, ticker, securityName, securityCurrency: String?
            let units: [Unit]
            struct Unit: Decodable, Equatable { let type, amount, currency: String }
        }
        struct Sample: Decodable { let file: String; let transactions: [Entry]; let errors: [String] }
        let cases: [Sample]
    }
    let directory = "reference/xtb-csv/"
    let golden = try JSONDecoder().decode(Golden.self, from: Data(
        contentsOf: ReferenceCase.resolve(directory + "xtb.pp-0.90.0.json")))
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    var count = 0
    for sample in golden.cases {
        let data = try Data(contentsOf: ReferenceCase.resolve(directory + sample.file))
        let result = parseXTBCSV(data, filename: sample.file, context: context)
        let main = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(sample.errors.isEmpty && result.errors.isEmpty && main.count == sample.transactions.count,
                    "XTB number of original entries: \(result.errors)")
        try require(result.warnings.count == 1, "XTB reports omitted paired transfers")
        count += 2
        for (row, expected) in zip(main, sample.transactions) {
            let units = row.units.map {
                Golden.Entry.Unit(type: $0.type, amount: scaledXTB($0.amount, by: 100), currency: $0.currency)
            }
            let security = result.securities.first { $0.id == row.securityId }
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            try require(row.type == expected.type && row.date == date && row.currency == expected.currency
                        && scaledXTB(row.amount, by: 100) == expected.amount
                        && scaledXTB(row.shares, by: 100_000_000) == expected.shares
                        && row.note == expected.note && units == expected.units
                        && security?.ticker == expected.ticker && security?.name == expected.securityName
                        && security?.currency == expected.securityCurrency,
                        "XTB original row: \(expected.type) \(date)")
            if row.ownerType == "portfolio" {
                let counterpart = result.transactions.first { $0.ownerType == "account" && $0.crossEntryId == row.crossEntryId }
                try require(row.crossEntryId != nil && counterpart?.amount == row.amount
                            && counterpart?.ownerId == "a" && counterpart?.shares == "0"
                            && counterpart?.units.isEmpty == true, "XTB trade cash side")
                count += 1
            }
            count += 1
        }
        var document = PortfolioDocument()
        document.accounts = [Account(id: "a", name: "XTB", currency: "EUR")]
        document.portfolios = [Portfolio(id: "p", name: "XTB", referenceAccountId: "a")]
        document.securities = result.securities
        document.transactions = result.transactions
        let roundtrip = try parsePortfolioXML(exportPortfolioXML(document))
        try require(roundtrip.transactions.count == result.transactions.count, "XTB XML roundtrip")
        count += 1
    }
    let sample = try String(contentsOf: ReferenceCase.resolve(directory + "EUR_account_sample.csv"), encoding: .utf8)
    let unrelated = parseXTBCSV(Data(sample.utf8), filename: "sample.csv", context: context)
    try require(!unrelated.errors.isEmpty && unrelated.transactions.isEmpty, "XTB filename currency is mandatory")
    let wrongAccount = parseXTBCSV(Data(sample.utf8), filename: "EUR_sample.csv",
                                   context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD"))
    try require(!wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty, "XTB target currency mismatch")
    let missingPeer = sample.replacingOccurrences(of: ";-5;6;", with: ";-4;6;")
    let transfer = parseXTBCSV(Data(missingPeer.utf8), filename: "EUR_sample.csv", context: context)
    try require(!transfer.errors.isEmpty && transfer.transactions.isEmpty, "XTB unbalanced transfer blocks file")
    let wrongSign = sample.replacingOccurrences(of: ";-10;4;", with: ";10;4;")
    let sign = parseXTBCSV(Data(wrongSign.utf8), filename: "EUR_sample.csv", context: context)
    try require(!sign.errors.isEmpty && !sign.transactions.contains { $0.type == "REMOVAL" },
                "XTB debit with positive sign is protected")
    let duplicateText = sample.replacingOccurrences(of: ";-10;4;", with: ";-10;1;")
    let duplicate = parseXTBCSV(Data(duplicateText.utf8), filename: "EUR_sample.csv", context: context)
    try require(!duplicate.errors.isEmpty && duplicate.transactions.isEmpty, "XTB duplicate row identity")
    return count + 5
}

private func scaledXTB(_ amount: String, by factor: Decimal) -> String {
    NSDecimalNumber(decimal: Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))! * factor).stringValue
}

struct XTBCSVCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.xtbcsv"
  static func run() async throws -> Int { try runXTBCSVChecks() }
}
