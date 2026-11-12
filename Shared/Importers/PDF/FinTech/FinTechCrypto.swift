import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechCrypto(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let title = "Sammelabrechnung (Kauf/-verkauf Kryptowerte)"
    let starts = lines.indices.filter { lines[$0].hasPrefix("Nr.") }
    guard lines.filter({ $0 == title }).count == 1, let first = starts.first,
          lines[..<first].contains(title),
          lines[..<first].filter({ $0.hasPrefix("Ihr Verwahrkonto bei Tangany GmbH: ") }).count == 1 else {
        throw PortfolioIOError.invalid("Flatex: the cryptocurrency statement has no unambiguous custody header and trade positions.")
    }
    let coins = ["BITCOIN": "BTC", "ETHEREUM": "ETH"]
    var identifiers = Set<String>()
    for (offset, start) in starts.enumerated() {
        let end = offset + 1 < starts.count ? starts[offset + 1] : lines.endIndex
        let body = lines[start..<end].joined(separator: "\n")
        let header = regexFirst(lines[start], "^Nr\\. *([0-9]+/[0-9]+) (Kauf|Verkauf) (.+)$")
        let shares = regexMatches(body, "^davon ausgef\\.[: ]+(\(pdfNumber)) St\\. Schlusstag[: ]+(\(pdfDay)), ([0-9]{2}:[0-9]{2}) Uhr$", options: .anchorsMatchLines)
        let prices = regexMatches(body, "^Kurs[: ]+(\(pdfNumber)) EUR Kurswert[: ]+(\(pdfNumber)) EUR$", options: .anchorsMatchLines)
        guard let header, let ticker = coins[header[3]], shares.count == 1, prices.count == 1,
              body.components(separatedBy: "\n").filter({ $0 == "Verwahrart : Kryptoverwahrung" }).count == 1,
              regexMatches(body, "^Devisenkurs[: ]+Provision[: ]+(\(pdfNumber)) EUR$", options: .anchorsMatchLines).count == 1,
              let gross = try finTechMoney(body, label: "Kurswert"),
              let net = try finTechMoney(body, label: "Endbetrag"), gross.currency == "EUR", net.currency == "EUR" else {
            throw PortfolioIOError.invalid("Flatex: the cryptocurrency position has unverified identity, price, currency or cash fields.")
        }
        let quantity = decimalValue(try importNumber(shares[0][1], locale: "de"))
        let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 10))
        let grossAmount = decimalValue(gross.amount), signedNet = decimalValue(net.amount)
        guard quantity > 0, quantity <= 10_000_000_000, price > 0, price <= 10_000_000_000,
              grossAmount > 0, grossAmount <= 10_000_000_000, rounded(quantity * price) == grossAmount else {
            throw PortfolioIOError.invalid("Flatex: the cryptocurrency quantity and unit price do not reconcile with its gross value.")
        }
        let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?[0-9.]+,[0-9]+ [A-Z]{3})"
        let labels = "Kurswert|Kurs|Provision|Eigene Spesen|\\* *Fremde Spesen|\\*+ *Einbeh\\. Steuer|Endbetrag|Gewinn/Verlust"
        for line in lines[start..<end] where regexFirst(line, "\(money)$") != nil {
            guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
                throw PortfolioIOError.invalid("Flatex: an unrecognized monetary field is present in the cryptocurrency trade.")
            }
        }
        let units = try finTechUnits(body, currency: "EUR", fx: nil, omitsForeignFee: false, refund: nil)
        let costs = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let buy = header[2] == "Kauf"
        let amount = buy ? grossAmount + costs : grossAmount - costs
        guard amount > 0, (buy ? -amount : amount) == signedNet else {
            throw PortfolioIOError.invalid("Flatex: cryptocurrency gross, costs and the signed settlement do not reconcile.")
        }
        let date = try importDate(shares[0][2] + " " + shares[0][3])
        let key = header[1] + " " + ticker + " " + header[2] + " " + date
        guard identifiers.insert(key).inserted else {
            throw PortfolioIOError.invalid("Flatex: repeated cryptocurrency trade position.")
        }
        let notes = regexMatches(body, "^.*((?:Vorgangs-Nr|Transaction No)\\.: .*)$", options: .anchorsMatchLines)
        guard notes.count <= 1 else { throw PortfolioIOError.invalid("Flatex: ambiguous cryptocurrency transaction reference.") }
        let security = try resolveStatementCoin(ticker, sourceName: header[3], context: context, result: &result)
        try appendImportTransaction(&result, context, type: buy ? "BUY" : "SELL", date: date,
                                    amount: decimalString(amount), currency: "EUR", shares: decimalString(quantity),
                                    securityID: security.id, units: units, note: notes.first?[1])
    }
}
