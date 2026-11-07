import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechTradeSummary(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let header = "^Nr\\. *([0-9]+/[0-9]+) (Kauf|Verkauf) (.+)$"
    let position = "^(.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\)$"
    let sections = lines.indices.filter { lines[$0].hasPrefix("Nr.") }
    let title = "Sammelabrechnung (Wertpapierkauf/-verkauf)"
    guard let first = sections.first, lines.filter({ $0 == title }).count == 1, lines[..<first].contains(title),
          lines[..<first].allSatisfy({ !($0.contains("Endbetrag") || $0.hasPrefix("davon ausgef.")) }) else {
        throw PortfolioIOError.invalid("Flatex: the summary trade positions are missing or misplaced.")
    }
    var blocks: [(key: String, identity: [String], type: String, lines: [String])] = []
    for (index, start) in sections.enumerated() {
        let end = index + 1 < sections.count ? sections[index + 1] : lines.endIndex
        guard let match = regexFirst(lines[start], header) else {
            throw PortfolioIOError.invalid("Flatex: unrecognized trade position in summary.")
        }
        let name: [String]
        let detailsStart: Int
        if let singleLine = regexFirst(match[3], position) {
            name = singleLine
            detailsStart = start + 1
        } else if start + 1 < end, let wrapped = regexFirst(match[3] + " " + lines[start + 1], position) {
            name = wrapped
            detailsStart = start + 2
        } else {
            throw PortfolioIOError.invalid("Flatex: missing or ambiguous ISIN and WKN in summary.")
        }
        let type = match[2] == "Kauf" ? "BUY" : "SELL"
        let key = match[1] + " " + type
        let details = Array(lines[detailsStart..<end])
        if start > first, lines[start - 1] == "folgende Geschäfte:",
           blocks.contains(where: { $0.key == key && $0.identity == name }),
           details.allSatisfy({ !$0.hasPrefix("davon ausgef.") && !$0.contains("Endbetrag") }) {
            // The tax disclosure names an already settled position without adding a trade.
            continue
        }
        if let last = blocks.indices.last, blocks[last].key == key, blocks[last].identity == name {
            // A page can repeat the open position. A complete duplicate will still fail the
            // field-count checks below, so a repeated booking cannot be silently discarded.
            blocks[last].lines += details
        } else {
            blocks.append((key, name, type, details))
        }
    }
    guard Set(blocks.map(\.key)).count == blocks.count else {
        throw PortfolioIOError.invalid("Flatex: repeated trade positions in summary.")
    }

    var deferredRefunds: [Transaction] = []
    var deferredFees: [Transaction] = []
    var groups: [[String]] = []
    for block in blocks {
        let all = block.lines.joined(separator: "\n")
        let settlements = block.lines.indices.filter { regexFirst(block.lines[$0], "\\bEndbetrag\\b") != nil }
        guard settlements.count == 1, let settlement = settlements.first else {
            throw PortfolioIOError.invalid("Flatex: the summary position must have one settlement amount.")
        }
        let body = block.lines[...settlement].joined(separator: "\n")
        let shares = regexMatches(body, "^davon ausgef\\.[: ]+(\(pdfNumber)) St\\.(?: |$)", options: .anchorsMatchLines)
        let dates = regexMatches(body, "(?:^| )Schlusstag[: ]+(\(pdfDay)), ([0-9]{2}:[0-9]{2})(?: |$)", options: .anchorsMatchLines)
        let prices = regexMatches(body, "^Kurs[: ]+(\(pdfNumber)) ([A-Z]{3})(?: |$)", options: .anchorsMatchLines)
        let rateLines = body.components(separatedBy: "\n").filter { $0.hasPrefix("Devisenkurs") }
        guard shares.count == 1, dates.count == 1, prices.count == 1, rateLines.count <= 1,
              let gross = try finTechMoney(body, label: "Kurswert"),
              let net = try finTechMoney(body, label: "Endbetrag"), gross.currency == net.currency,
              ["EUR", "USD"].contains(net.currency), ["EUR", "USD"].contains(prices[0][2]) else {
            throw PortfolioIOError.invalid("Flatex: incomplete or unverified trade fields in summary.")
        }
        let money = "(?:[A-Z]{3} +[+-]?[0-9.]+,[0-9]+|[+-]?[0-9.]+,[0-9]+ +[A-Z]{3})"
        let labels = "Kurs|Kurswert|Endbetrag|Provision|Eigene Spesen|\\* *Fremde Spesen|\\*+ *Einbeh\\. (?:Steuer|KESt|SichSt)|Gez\\. (?:Quellenst\\.|Quellensteuer)|(?:Bemessungs)?grundlage|Gewinn/Verlust"
        for line in body.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
            guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
                throw PortfolioIOError.invalid("Flatex: an unrecognized amount is present in the summary trade.")
            }
        }
        let details = "Courtage|Tradinggebühr|Regulierung|Schlussnoten|Finanztransaktionssteuer|Sonstige|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer"
        for line in block.lines.dropFirst(settlement + 1) where regexFirst(line, "\(money)$") != nil {
            guard regexFirst(line, "(?:^| )(?:\(details))[: ]+\(money)$") != nil else {
                throw PortfolioIOError.invalid("Flatex: an unrecognized amount follows the trade settlement.")
            }
        }
        let quantity = try importNumber(shares[0][1], locale: "de")
        let price = try importNumber(prices[0][1], locale: "de")
        let currency = net.currency, quoteCurrency = prices[0][2]
        let rateLine = rateLines.first ?? "Devisenkurs :"
        let printedRate = regexFirst(rateLine, "^Devisenkurs[: ]+(\(pdfNumber))(?:\\(x\\))?(?: |$)")
        guard printedRate != nil || regexFirst(rateLine, "^Devisenkurs[: ]*(?:Provision[: ]|$)") != nil else {
            throw PortfolioIOError.invalid("Flatex: the exchange rate in the trade summary is malformed.")
        }
        let fx = try printedRate.map { try FinTechFX($0[1]) }
        let grossAmount = decimalValue(gross.amount)
        let quoteGross = rounded(decimalValue(quantity) * decimalValue(price))
        let signedNet = decimalValue(net.amount)
        let isBuy = block.type == "BUY"
        guard decimalValue(quantity) > 0, decimalValue(price) >= 0, grossAmount > 0,
              isBuy ? signedNet < 0 : signedNet != 0 else {
            throw PortfolioIOError.invalid("Flatex: price, quantity or cash direction does not reconcile in summary.")
        }
        if quoteCurrency == currency {
            guard quoteGross == grossAmount else { throw PortfolioIOError.invalid("Flatex: price and quantity do not reconcile in summary.") }
        } else {
            guard currency == "EUR", quoteCurrency == "USD", let fx,
                  decimalValue(try fx.dollars(gross.amount)) == quoteGross else {
                throw PortfolioIOError.invalid("Flatex: quoted price and converted trade gross do not reconcile in summary.")
            }
        }
        let tax = try finTechMoney(body, label: "\\*\\* *Einbeh\\. Steuer", required: false)
        let refund = tax.flatMap { value in decimalValue(value.amount) < 0 ? value : nil }
        var refunded: Decimal = 0
        if let refund {
            guard !isBuy, ["EUR", "USD"].contains(refund.currency), all.contains("negative Werte bedeuten Steuererstattung") ||
                    all.contains("Einbehaltene Kapitalertragsteuer") else {
                throw PortfolioIOError.invalid("Flatex: unverified tax refund in trade summary.")
            }
            let components = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
                try finTechMoney(all, label: $0, required: false)
            }
            if !components.isEmpty {
                guard components.count == 3, components.allSatisfy({ $0.currency == refund.currency && decimalValue($0.amount) <= 0 }),
                      components.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(refund.amount) else {
                    throw PortfolioIOError.invalid("Flatex: the summary tax refund does not match its printed components.")
                }
            }
            if refund.currency == currency {
                refunded = -decimalValue(refund.amount)
            } else if currency == "USD", refund.currency == "EUR", let fx {
                refunded = decimalValue(try fx.dollars(absolute(refund.amount)))
            } else {
                throw PortfolioIOError.invalid("Flatex: the foreign tax refund needs a verified conversion.")
            }
            guard refunded > 0 else { throw PortfolioIOError.invalid("Flatex: the converted tax refund is zero.") }
        }
        var units = try finTechUnits(body, currency: currency, fx: fx, omitsForeignFee: false, refund: refund?.amount)
        let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let amount = isBuy ? grossAmount + charges : grossAmount - charges
        let separateFees = !isBuy && amount < 0 && refunded == 0 &&
            units.allSatisfy { $0.type == "FEE" || decimalValue($0.amount) == 0 }
        guard (amount > 0 || separateFees), (isBuy ? -amount : amount + refunded) == signedNet else {
            throw PortfolioIOError.invalid("Flatex: gross, charges and final amount do not reconcile in summary.")
        }
        let note = try finTechNote(all)
        let date = try importDate(dates[0][1] + " " + dates[0][2])
        let isin = block.identity[2]
        let security = try importSecurity(&result, context, name: block.identity[1], isin: isin, wkn: block.identity[3], currency: quoteCurrency)
        var refundUnits: [TransactionUnit] = []
        if security.currency != currency {
            guard currency == "EUR", security.currency == "USD", security.isin == isin, !separateFees,
                  let conversion = fx else {
                throw PortfolioIOError.invalid("Flatex: the security currency requires a verified conversion in this summary.")
            }
            func grossUnit(_ value: String) throws -> TransactionUnit {
                TransactionUnit(type: "GROSS_VALUE", amount: value, currency: currency,
                                forexAmount: try conversion.dollars(value), forexCurrency: security.currency,
                                exchangeRate: conversion.inverse)
            }
            units.insert(try grossUnit(gross.amount), at: 0)
            if refunded > 0 { refundUnits = [try grossUnit(decimalString(refunded))] }
        } else if security.currency != quoteCurrency {
            throw PortfolioIOError.invalid("Flatex: the existing security currency conflicts with the printed quote.")
        }
        let firstBooking = result.transactions.count
        try appendImportTransaction(&result, context, type: block.type, date: date,
                                    amount: decimalString(separateFees ? grossAmount : amount),
                                    currency: currency, shares: quantity, securityID: security.id, units: separateFees ? [] : units, note: note)
        if refunded > 0 || separateFees {
            guard let note else { throw PortfolioIOError.invalid("Flatex: a separate tax or fee booking must identify its sale.") }
            try appendImportTransaction(&result, context, type: separateFees ? "FEES" : "TAX_REFUND",
                                        date: date, amount: decimalString(separateFees ? charges : refunded),
                                        currency: currency, shares: quantity, securityID: security.id, units: refundUnits, note: note)
            groups.append(result.transactions[firstBooking...].map(\.id))
            let extra = result.transactions.removeLast()
            // PP lists the summary trades first, followed by refunds and fees.
            if separateFees { deferredFees.append(extra) } else { deferredRefunds.append(extra) }
        }
    }
    result.transactions += deferredRefunds
    result.transactions += deferredFees
    if !groups.isEmpty { result.atomicBookingGroups = groups }
}
