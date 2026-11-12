import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechRedemptions(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let position = "^(Depotausgang|Bestandsausbuchung) (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])\\)$"
    let starts = lines.indices.filter {
        regexFirst(lines[$0], "^(?:Depotausgang|Bestandsausbuchung|Gutschrifts- / Belastungsanzeige)(?: |$)") != nil
    }
    guard !starts.isEmpty else { throw PortfolioIOError.invalid("Flatex: no identified redemption position.") }
    var refunds: [Transaction] = [], groups: [[String]] = [], identifiers = Set<String>()
    for (offset, start) in starts.enumerated() {
        let end = offset + 1 < starts.count ? starts[offset + 1] : lines.endIndex
        let body = lines[start..<end].joined(separator: "\n")
        let name: String, isin: String, wkn: String?, printedQuantity: String?
        let worthless = lines[start].hasPrefix("Bestandsausbuchung")
        if let identity = regexFirst(lines[start], position) {
            name = identity[2]; isin = identity[3]; wkn = nil; printedQuantity = nil
        } else {
            let table = regexMatches(body, "^([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+) (\(pdfNumber))$", options: .anchorsMatchLines)
            guard table.count == 1, body.contains("buchen wir folgenden Bestand aus Ihrem\nDepot aus.") else {
                throw PortfolioIOError.invalid("Flatex: the redemption table is incomplete.")
            }
            name = table[0][3]; isin = table[0][2]; wkn = table[0][1]; printedQuantity = table[0][4]
        }
        let quantities = regexMatches(body, "^(?:Stk|St|Stck)\\./Nominale\\**[: ]+(\(pdfNumber))(?: (?:Stk|St\\.|Betrag/Stck\\.))", options: .anchorsMatchLines)
        let prices = regexMatches(body, "(?:^| )Betrag/(?:Stk|Stck\\.)[: ]+(\(pdfNumber)) ([A-Z]{3})(?: |$)", options: .anchorsMatchLines)
        let dates = regexMatches(body, "^F.lligkeitstag[: ]+(\(pdfDay))(?: |$)", options: .anchorsMatchLines)
        guard quantities.count == 1, prices.count == 1, prices[0][2] == "EUR", dates.count == 1 else {
            throw PortfolioIOError.invalid("Flatex: the redemption needs an explicit EUR unit amount, quantity and maturity date.")
        }
        let shares = try importNumber(quantities[0][1], locale: "de")
        let unitPrice = try importNumber(prices[0][1], locale: "de", precision: 14)
        let quantity = decimalValue(shares), price = decimalValue(unitPrice)
        guard quantity > 0, quantity <= 10_000_000_000, price >= 0, price <= 10_000_000_000,
              try printedQuantity.map({ decimalValue(try importNumber($0, locale: "de")) == quantity }) ?? true else {
            throw PortfolioIOError.invalid("Flatex: the redemption quantities disagree or exceed the supported range.")
        }
        let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?[0-9.]+,[0-9]+ [A-Z]{3})"
        let labels = "Einbeh\\. Steuer\\**|Geldgegenwert\\**|Steuer|Betrag/(?:Stk|Stck\\.)|Steuerpfl\\. Ertrag|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer"
        for line in lines[start..<end] where regexFirst(line, "\(money)$") != nil {
            guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
                throw PortfolioIOError.invalid("Flatex: unrecognized amount in the redemption.")
            }
        }
        guard let tax = try finTechMoney(body, label: "Einbeh\\. Steuer\\**"), tax.currency == "EUR" else {
            throw PortfolioIOError.invalid("Flatex: the redemption tax currency is unverified.")
        }
        let taxAmount = decimalValue(tax.amount)
        if let repeated = try finTechMoney(body, label: "Steuer", required: false) {
            guard repeated.currency == tax.currency, repeated.amount == tax.amount else {
                throw PortfolioIOError.invalid("Flatex: repeated redemption tax amounts disagree.")
            }
        }
        let note = try finTechNote(body)
        guard let note, identifiers.insert(note).inserted else {
            throw PortfolioIOError.invalid("Flatex: the redemption is missing a unique transaction reference.")
        }
        let date = try importDate(dates[0][1])
        let amount: Decimal
        let type: String
        if worthless {
            guard body.contains("Bestand haben wir wertlos ausgebucht"), price == 0, taxAmount == 0,
                  try finTechMoney(body, label: "Geldgegenwert\\**", required: false) == nil else {
                throw PortfolioIOError.invalid("Flatex: the worthless write-off conflicts with its printed amounts.")
            }
            amount = 0; type = "DELIVERY_OUTBOUND"
        } else {
            guard let cash = try finTechMoney(body, label: "Geldgegenwert\\**"), cash.currency == "EUR",
                  decimalValue(cash.amount) >= 0, decimalValue(cash.amount) <= 10_000_000_000 else {
                throw PortfolioIOError.invalid("Flatex: the redemption settlement is missing or invalid.")
            }
            let gross = decimalValue(cash.amount) + taxAmount
            // The explicit settlement fixes the cash value. A unit price printed with fewer
            // decimals can only establish its rounding interval.
            let digits = prices[0][1].split(separator: ",").last?.count ?? 0
            guard digits <= 14 else {
                throw PortfolioIOError.invalid("Flatex: unsupported printed price precision.")
            }
            let halfQuantum = NSDecimalNumber(mantissa: 1, exponent: Int16(-digits), isNegative: false).decimalValue / 2
            guard gross > 0, abs(quantity * price - gross) <= quantity * halfQuantum + Decimal(string: "0.005")! else {
                throw PortfolioIOError.invalid("Flatex: the redemption settlement contradicts the printed unit amount.")
            }
            if taxAmount < 0 {
                let components = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
                    try finTechMoney(body, label: $0, required: false)
                }
                guard body.contains("negative Werte bedeuten Steuererstattung"),
                      components.isEmpty || (components.count == 3
                          && components.allSatisfy { $0.currency == "EUR" && decimalValue($0.amount) <= 0 }
                          && components.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == taxAmount) else {
                    throw PortfolioIOError.invalid("Flatex: the redemption tax refund has an inconsistent breakdown.")
                }
            }
            amount = taxAmount < 0 ? gross : decimalValue(cash.amount)
            type = "SELL"
        }
        let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: "EUR")
        guard security.currency == "EUR" else { throw PortfolioIOError.invalid("Flatex: the redemption needs the security's EUR currency.") }
        // The tabular variant omits a zero withholding unit in the original.
        let units = taxAmount < 0 || (printedQuantity != nil && taxAmount == 0) ? [] : [TransactionUnit(type: "TAX", amount: tax.amount, currency: "EUR")]
        let firstBooking = result.transactions.count
        try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
                                    currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
        if taxAmount < 0 {
            try appendImportTransaction(&result, context, type: "TAX_REFUND", date: date, amount: decimalString(-taxAmount),
                                        currency: "EUR", shares: shares, securityID: security.id, note: note)
            groups.append(result.transactions[firstBooking...].map(\.id))
            refunds.append(result.transactions.removeLast())
        }
    }
    result.transactions += refunds
    if !groups.isEmpty { result.atomicBookingGroups = groups }
}
