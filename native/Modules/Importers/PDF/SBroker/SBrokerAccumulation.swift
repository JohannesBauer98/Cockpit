import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendSBrokerAccumulation(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let identities = regexMatches(text, "^Gattungsbezeichnung ISIN\\n(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9])$", options: .anchorsMatchLines)
    let positions = regexMatches(text, "^STK (\(pdfNumber)) (\(pdfDay)) (\(pdfDay)) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let cashRows = regexMatches(text, "^Wert(?: Konto-Nr\\.)?(?: Devisenkurs)? Betrag zu Ihren (Lasten|Gunsten)\\n(\(pdfDay))(?: ([0-9/]+))?(?: ([A-Z]{3})/([A-Z]{3}) (\(pdfNumber)))? ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let income = regexMatches(text, "^Ertrag für ([0-9]{4}) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let liquidity = regexMatches(text, "^Steuerliquidität ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let taxPattern = "^einbehalten(?:e|er) (Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer(?: Ehegatte/Lebenspartner)?) ([A-Z]{3}) (\(pdfNumber))$"
    let taxes = regexMatches(text, taxPattern, options: .anchorsMatchLines)
    let taxLines = text.components(separatedBy: "\n").filter { $0.hasPrefix("einbehalten") }
    guard identities.count == 1, positions.count == 1, cashRows.count == 1, income.count == 1, liquidity.count == 1,
          Set(taxes.map { $0[1] }).count == taxes.count, (3...4).contains(taxes.count), taxes.count == taxLines.count,
          taxes.contains(where: { $0[1] == "Kapitalertragsteuer" }), taxes.contains(where: { $0[1] == "Solidaritätszuschlag" }),
          taxes.contains(where: { $0[1] == "Kirchensteuer" }) else {
        throw PortfolioIOError.invalid("S Broker: the accumulation tax statement has incomplete or ambiguous financial fields.")
    }
    let position = positions[0], cash = cashRows[0], currency = cash[7], securityCurrency = position[4]
    guard currency == "EUR", income[0][2] == securityCurrency, liquidity[0][1] == currency,
          taxes.allSatisfy({ $0[2] == currency }), cash[2] == position[3] else {
        throw PortfolioIOError.invalid("S Broker: the accumulation currencies or payment dates disagree.")
    }
    func number(_ text: String, precision: Int = 2) throws -> Decimal {
        decimalValue(try importNumber(text, locale: "de", precision: precision))
    }
    let shares = try number(position[1], precision: 8)
    let distributionPrice = try number(position[5], precision: 8)
    let distribution = try number(income[0][3])
    let amount = try number(cash[8])
    let taxAmount = try taxes.reduce(Decimal.zero) { try $0 + number($1[3]) }
    let available = try number(liquidity[0][2])
    let delta = taxAmount - available
    guard shares > 0, shares <= 10_000_000_000, distributionPrice >= 0, distributionPrice <= 10_000_000_000,
          amount > 0, amount <= 10_000_000_000, distribution >= 0,
          rounded(shares * distributionPrice) == distribution,
          cash[1] == "Lasten" ? delta == amount : -delta == amount else {
        throw PortfolioIOError.invalid("S Broker: withheld taxes, tax liquidity and the printed cash amount do not reconcile.")
    }
    var units: [TransactionUnit] = []
    if securityCurrency != currency {
        guard cash[4] == currency, cash[5] == securityCurrency, !cash[6].isEmpty else {
            throw PortfolioIOError.invalid("S Broker: the foreign accumulation tax needs an explicit currency pair and rate.")
        }
        let rate = try number(cash[6], precision: 10)
        guard rate >= Decimal(string: "0.000001")!, rate <= 1_000_000 else {
            throw PortfolioIOError.invalid("S Broker: the accumulation exchange rate is outside the supported range.")
        }
        let reciprocal = 1 / rate, lower = rounded(reciprocal, scale: 10, mode: .down)
        let inverse = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: currency,
                                     forexAmount: decimalString(rounded(amount * rate)), forexCurrency: securityCurrency,
                                     exchangeRate: decimalString(inverse)))
    } else if !cash[6].isEmpty {
        guard cash[4] == currency, cash[5] == currency, try number(cash[6], precision: 10) == 1 else {
            throw PortfolioIOError.invalid("S Broker: an identical-currency tax statement requires a unit rate.")
        }
    }
    let references = Set(regexMatches(text, "^[0-9/]+ ([0-9]{5,})(?: [0-9]+)?(?: DEPOTNUMMER=.*)?$", options: .anchorsMatchLines).map { $0[1] })
    guard references.count == 1, let reference = references.first else {
        throw PortfolioIOError.invalid("S Broker: the accumulation statement needs one unique settlement reference.")
    }
    let security = try importSecurity(&result, context, name: identities[0][1], isin: identities[0][2], currency: securityCurrency)
    guard security.currency == securityCurrency else {
        throw PortfolioIOError.invalid("S Broker: the existing security currency conflicts with the accumulation statement.")
    }
    let note = "Abrechnungs-Nr. " + reference + " | Ertragsthesaurierung für " + income[0][1]
        + " (" + income[0][3] + " " + securityCurrency + ")"
    try appendImportTransaction(&result, context, type: cash[1] == "Lasten" ? "TAXES" : "TAX_REFUND",
                                date: try importDate(cash[2]), amount: decimalString(amount), currency: currency,
                                shares: decimalString(shares), securityID: security.id, units: units, note: note)
}
