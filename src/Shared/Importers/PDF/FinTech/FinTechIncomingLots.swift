import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechIncomingLots(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let starts = lines.indices.filter { lines[$0].hasPrefix("Depoteingang ") }
    guard !starts.isEmpty, regexFirst(text, "^(?:Depotausgang|Bestandsausbuchung) ", options: .anchorsMatchLines) == nil else {
        throw PortfolioIOError.invalid("Flatex: incoming and outgoing lots need separate document evidence.")
    }
    var identifiers = Set<String>()
    for (offset, start) in starts.enumerated() {
        let end = offset + 1 < starts.count ? starts[offset + 1] : lines.endIndex
        let body = lines[start..<end].joined(separator: "\n")
        let identity = regexFirst(lines[start], "^Depoteingang (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])\\)$")
        let quantities = regexMatches(body, "^Stk\\./Nominale[: ]+(\(pdfNumber)) (Stk|EUR)(?: |$)", options: .anchorsMatchLines)
        let prices = regexMatches(body, "^Kurs[: ]+(\(pdfNumber)) EUR Devisenkurs[: ]+(\(pdfNumber))$", options: .anchorsMatchLines)
        let dates = regexMatches(body, "^Datum[: ]+(\(pdfDay))$", options: .anchorsMatchLines)
        guard let identity, quantities.count == 1, prices.count == 1, dates.count == 1,
              body.components(separatedBy: "\n").filter({ $0 == "Anschaffungsdaten" }).count == 1,
              decimalValue(try importNumber(prices[0][2], locale: "de")) == 1,
              let tax = try finTechMoney(body, label: "Einbeh\\. Steuer\\**"),
              tax.currency == "EUR", tax.amount == "0" else {
            throw PortfolioIOError.invalid("Flatex: the incoming lot needs EUR acquisition data, a unit rate and zero tax.")
        }
        let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?[0-9.]+,[0-9]+ [A-Z]{3})"
        for line in lines[start..<end] where regexFirst(line, "\(money)$") != nil {
            guard regexFirst(line, "(?:^| )Einbeh\\. Steuer\\**[: ]+\(money)$") != nil else {
                throw PortfolioIOError.invalid("Flatex: unrecognized amount on the incoming lot.")
            }
        }
        let nominal = decimalValue(try importNumber(quantities[0][1], locale: "de"))
        let quantity = nominal / (quantities[0][2] == "EUR" ? 100 : 1)
        let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 14))
        let digits = prices[0][1].split(separator: ",").last?.count ?? 0
        guard digits <= 14 else {
            throw PortfolioIOError.invalid("Flatex: unsupported printed price precision.")
        }
        let halfQuantum = NSDecimalNumber(mantissa: 1, exponent: Int16(-digits), isNegative: false).decimalValue / 2
        let amount = rounded(quantity * price)
        guard quantity > 0, quantity <= 10_000_000_000, price > 0, price <= 10_000_000_000,
              amount > 0, amount <= 10_000_000_000,
              rounded(quantity * (price - halfQuantum)) == amount,
              rounded(quantity * (price + halfQuantum)) == amount else {
            throw PortfolioIOError.invalid("Flatex: the incoming lot's printed price does not establish an unambiguous cent value.")
        }
        guard let note = try finTechNote(body), identifiers.insert(note).inserted else {
            throw PortfolioIOError.invalid("Flatex: the incoming lot needs a unique transaction reference.")
        }
        let security = try importSecurity(&result, context, name: identity[1], isin: identity[2], currency: "EUR")
        guard security.currency == "EUR" else {
            throw PortfolioIOError.invalid("Flatex: the incoming security needs verified EUR acquisition data.")
        }
        try appendImportTransaction(&result, context, type: "DELIVERY_INBOUND", date: try importDate(dates[0][1]),
                                    amount: decimalString(amount), currency: "EUR", shares: decimalString(quantity),
                                    securityID: security.id, units: [TransactionUnit(type: "TAX", amount: "0", currency: "EUR")], note: note)
    }
    result.warnings.append("Flatex: incoming lots use their historical acquisition dates and the full printed price. PP 0.90.0 rounds the unit price to cents first and truncates fractional cents, which can change the acquisition value.")
}
