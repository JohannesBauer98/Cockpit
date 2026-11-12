import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP 0.90.0 ComdirectPDFExtractor and ExtractorUtils.fixGrossValue semantics.
import Foundation
import PortfolioCore

func correctComdirectDiscountGross(_ transaction: Transaction, original: TransactionUnit) throws -> TransactionUnit {
    guard let foreign = original.forexAmount, let currency = original.forexCurrency, let rateText = original.exchangeRate else { throw PortfolioIOError.invalid("Rabattierte Bruttoeinheit unvollständig") }
    if let preserved = try? buildGrossValueUnit(transaction: transaction, forexAmount: foreign, forexCurrency: currency, exchangeRate: rateText) { return preserved }
    let charges = transaction.units.filter { $0.type == "FEE" || $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let gross = decimalValue(transaction.amount) - charges, rate = decimalValue(rateText)
    guard gross > 0, rate > 0 else { throw PortfolioIOError.invalid("Ungültiger rabattierter Bruttobetrag") }
    // Original fallback divides scaled money with MathContext(10, HALF_UP), then HALF_EVEN.
    let scaled = gross * 100 / rate
    var normalized = scaled, order = 0
    while normalized >= 10 { normalized /= 10; order += 1 }
    while normalized < 1 { normalized *= 10; order -= 1 }
    let significant = rounded(scaled, scale: 9 - order)
    let recalculated = rounded(significant, scale: 0, mode: .bankers) / 100
    return try buildGrossValueUnit(transaction: transaction, forexAmount: decimalString(recalculated), forexCurrency: currency, exchangeRate: rateText)
}

func validateComdirectTradeTaxCurrencies(_ text: String, tax: [String], beforeAmount: String, currency: String, date: String) throws {
    let compact = text.replacingOccurrences(of: "[ \\t_]", with: "", options: .regularExpression)
    let before = try pdfMatch(compact, "^ZuIhrenGunstenvorSteuern:([A-Z]{3})-?([0-9.,]+)([A-Z]{3})-?([0-9.,]+)$", "Mehrwährungs-Vorsteuerbetrag")
    let after = try pdfMatch(compact, "^ZuIhrenGunstennachSteuern:([A-Z]{3})-?([0-9.,]+)$", "Mehrwährungs-Nachsteuerbetrag")
    let day = try pdfMatch(compact, "^Wertpapierverkauf.*vom(\(pdfDay))$", "Steuer-Ausführungstag")[1]
    let rate = try importNumber(pdfMatch(compact, "^UmrechnungenzumDevisenkurs([0-9.,]+)$", "Steuerdevisenkurs")[1], locale: "de", precision: 10)
    let value = decimalValue(try pdfAmount(tax[5]))
    let refund = tax[1].hasPrefix("erstattete")
    guard before[1] == tax[2], before[3] == currency, tax[2] != currency, after[1] == currency,
        try pdfAmount(before[4]) == beforeAmount,
        String(try importDate(day).prefix(10)) == String(date.prefix(10)), decimalValue(rate) > 0,
        decimalValue(try pdfAmount(after[2])) == decimalValue(beforeAmount) + (refund ? value : -value)
    else { throw PortfolioIOError.invalid("Mehrwährungs-Steuerbehandlung passt nicht zur Abrechnung") }
    if !refund {
        let basis = try pdfMatch(compact, "^Steuerbemessungsgrundlage(?:\\([0-9]+\\))*([A-Z]{3})(-?)([0-9.,]+)$", "Mehrwährungs-Steuerbemessungsgrundlage")
        guard basis[1] == tax[2], basis[2].isEmpty,
            rounded(decimalValue(try pdfAmount(basis[3])) * rounded(1 / decimalValue(rate), scale: 10)) <= decimalValue(beforeAmount)
        else { throw PortfolioIOError.invalid("Erhöhte oder unklare Fremdwährungs-Steuerbasis benötigt zusätzliche Bruttokorrektur") }
    }
    // Validate the two explicitly printed amounts against PP's Unit rounding interval.
    // No synthetic FX unit is stored: original same-currency security/account tax has none.
    let validation = Transaction(id: "tax-validation", ownerType: "portfolio", ownerId: "", type: "SELL", date: date, amount: decimalString(value), currency: currency, shares: "0")
    _ = try buildGrossValueUnit(transaction: validation, forexAmount: pdfAmount(tax[3]), forexCurrency: tax[2], exchangeRate: rate)
}
