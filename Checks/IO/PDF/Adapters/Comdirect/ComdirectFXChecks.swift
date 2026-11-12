import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runComdirectFXChecks() throws -> Int {
    let root = CheckPaths.repository
    func input(_ name: String) throws -> String { try String(contentsOf: ReferenceCase.resolve("reference/importers/comdirect-" + name + ".txt"), encoding: .utf8) }
    func row(_ text: String, starts: String, replacement: String) -> String {
        text.components(separatedBy: .newlines).map { line in
            line.replacingOccurrences(of: "[\\s_]", with: "", options: .regularExpression).hasPrefix(starts) ? replacement : line
        }.joined(separator: "\n")
    }
    let eur = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    let usd = ImportContext(accountId: "usd", portfolioId: "p", accountCurrency: "USD")
    let fund = try input("KaufMitSteuerbehandlung05")
    try require(!parsePDFText(fund.replacingOccurrences(of: "0,68-", with: "0,69-"), context: eur).errors.isEmpty, "Comdirect FX rebate must match foreign settlement")
    try require(!parsePDFText(fund.replacingOccurrences(of: "28,06", with: "28,07"), context: eur).errors.isEmpty, "Foreign fund settlement cannot disagree with rebate")
    try require(!parsePDFText(fund.replacingOccurrences(of: "1,123400", with: "0,000000"), context: eur).errors.isEmpty, "Discount gross recalculation needs positive bank rate")
    let sale = try input("VerkaufMitSteuerbehandlung08")
    let wrongCurrency = row(sale, starts: "abgeführteSteuern", replacement: "abgeführte Steuern EUR -803,83 CHF -958,34")
    try require(!parsePDFText(wrongCurrency, context: usd).errors.isEmpty, "Dual tax currency must match cash account")
    let wrongNet = row(sale, starts: "ZuIhrenGunstennachSteuern:", replacement: "Zu Ihren Gunsten nach Steuern: USD 9.903,03")
    try require(!parsePDFText(wrongNet, context: usd).errors.isEmpty, "Dual tax statement must reconcile after-tax net")
    let wrongDate = row(sale, starts: "SteuerlicheBehandlung:", replacement: "Steuerliche Behandlung: Wertpapierverkauf Nr. 92042963 vom 11.03.2021")
    try require(!parsePDFText(wrongDate, context: usd).errors.isEmpty, "Dual tax date must match actual trade date")
    let inflatedBasis = row(sale, starts: "Steuerbemessungsgrundlage", replacement: "Steuerbemessungsgrundlage (1) EUR 40.000,00")
    try require(!parsePDFText(inflatedBasis, context: usd).errors.isEmpty, "Higher foreign tax assessment requiring gross correction remains unsupported")
    let refund = parsePDFText(try input("VerkaufMitSteuerbehandlung09"), context: usd)
    let cash = refund.transactions.filter { $0.ownerType == "account" }.reduce(Decimal.zero) { $0 + Decimal(string: $1.amount)! }
    try require(refund.errors.isEmpty && cash == Decimal(string: "15958.22") && refund.transactions.filter { $0.type == "TAX_REFUND" }.count == 1, "USD sale plus separate tax refund reproduces printed total cash")
    let nominal = try input("KaufMitSteuerbehandlung16")
    let nominalResult = parsePDFText(nominal, context: eur)
    try require(nominalResult.errors.isEmpty && nominalResult.transactions.first?.shares == "10" && nominalResult.transactions.first?.amount == "1000", "Comdirect percentage nominal scales by 100")
    try require(!parsePDFText(nominal.replacingOccurrences(of: "100%", with: "100"), context: eur).errors.isEmpty, "Nominal quantity requires explicit percentage quote")
    return 10
}

struct ComdirectFXCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.comdirectfx"
  static func run() async throws -> Int { try runComdirectFXChecks() }
}
