import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let tigerSigned = "-?" + tigerNumber
private let tigerSymbolGroup = "(" + tigerTicker + ")"
private let tigerDatedTrade = "^" + tigerSymbolGroup + " (" + tigerDay + "), (" + tigerClock + "), GMT[+-][0-9]{1,2} "
private let tigerOldAmounts = "(" + tigerNumber + ") (" + tigerNumber + ") " + tigerNumber + " (" + tigerNumber + ")"
private let tigerLocalTime = " (" + tigerClock + "),"

func tigerTrades(_ rows: [String]) throws -> (bookings: [TigerBooking], requiresCashReconciliation: Bool) {
    let section = tigerSection(rows, start: "Trades", end: ["Open Positions", "Holdings", "Deposits & Withdrawals",
        "Dividends", "Withholding Tax", "Financial Instrument Information"])
    var bookings: [TigerBooking] = []
    var requiresCashReconciliation = false
    var index = 0
    while index < section.count {
        try Task.checkCancellation()
        let remaining = Array(section[index..<min(index + 8, section.count)])
        let line = section[index]
        if line == "Settlement Fee:" {
            bookings.append(try tigerLateTrade(remaining))
            index += 8
        } else if line.hasPrefix("Settlement Fee: ") {
            bookings.append(try tigerSettlementTrade(remaining))
            index += 3
        } else if line.hasPrefix("Commission: ") {
            if remaining.count >= 6, regexFirst(remaining[2], "^US [A-Z]+ Open ") != nil {
                bookings.append(try tigerWrappedCommissionTrade(remaining))
                requiresCashReconciliation = true
                index += 6
            } else {
                bookings.append(try tigerSplitTrade(remaining))
                index += 3
            }
        } else if let booking = try tigerInlineTrade(line) {
            bookings.append(booking)
            index += 1
        } else {
            if line.contains("Commission:") || line.contains("Platform Fee:") ||
                regexFirst(line, "^" + tigerTicker + " (?:[A-Z]{2} |" + tigerDay + ", )") != nil {
                throw tigerError("Der Auszug enthält eine noch nicht belegte Handelszeile.")
            }
            index += 1
        }
    }
    if !section.isEmpty && bookings.isEmpty {
        throw tigerError("Der Handelsabschnitt enthält keine eindeutig erfassten Käufe.")
    }
    return (bookings, requiresCashReconciliation)
}

private func tigerWrappedCommissionTrade(_ rows: [String]) throws -> TigerBooking {
    let zero = "0(?:\\.0+)?"
    guard rows.count >= 6, let day = regexFirst(rows[0], "^Commission: (" + tigerDay + ")$"),
          let name = regexFirst(rows[1], "^(.+) ([0-9]{4})-$"),
          let trade = regexFirst(rows[2], "^US [A-Z]+ Open (" + tigerNumber + ") (" + tigerNumber
                                 + ") (" + tigerNumber + ") " + zero + " -(" + tigerNumber + ")$"),
          let tail = regexFirst(rows[3], "^\\(" + tigerSymbolGroup + "\\) Platform Fee: " + zero + " " + zero
                                + tigerLocalTime + " US USD$"),
          let settlement = regexFirst(rows[4], "^[0-9]{2}-[0-9]{2}$"),
          let platform = regexFirst(rows[5], "^-(" + tigerNumber + ") /Eastern$") else {
        throw tigerError("The wrapped commission purchase has incomplete amounts, dates, currency or fees.")
    }
    guard try importDate(name[2] + "-" + settlement[0]) >= importDate(day[1]) else {
        throw tigerError("The wrapped purchase settlement precedes its execution.")
    }
    var booking = try tigerPurchase(ticker: tail[1], date: day[1], time: tail[2], shares: trade[1],
                                   price: trade[2], gross: trade[3], fees: [platform[1], trade[4]])
    booking.printedSecurityName = name[1]
    return booking
}

private func tigerSettlementTrade(_ rows: [String]) throws -> TigerBooking {
    let feePattern = "^-(" + tigerNumber + ")$"
    let pattern = tigerDatedTrade + tigerOldAmounts + " Commission: -(" + tigerNumber + ") -(" +
        tigerNumber + ") " + tigerSigned + " " + tigerSigned + "$"
    guard rows.count >= 3,
          let settlement = regexFirst(String(rows[0].dropFirst("Settlement Fee: ".count)), feePattern),
          let trade = regexFirst(rows[1], pattern), rows[2].hasPrefix("Platform Fee: "),
          let platform = regexFirst(String(rows[2].dropFirst("Platform Fee: ".count)), feePattern) else {
        throw tigerError("Handelszeile und getrennte Gebühren sind nicht eindeutig zugeordnet.")
    }
    guard try tigerValue(settlement[1]) == 0 else {
        throw tigerError("Die Abwicklungsgebühr fehlt im Zahlbetrag des Originalimports.")
    }
    return try tigerPurchase(ticker: trade[1], date: trade[2], time: trade[3], shares: trade[4],
        price: trade[5], gross: trade[6], fees: [trade[7], trade[8], settlement[1], platform[1]])
}

private func tigerInlineTrade(_ line: String) throws -> TigerBooking? {
    let inline = tigerDatedTrade + tigerOldAmounts + " Commission: -(" + tigerNumber + ") *Platform Fee: -(" +
        tigerNumber + ") -(" + tigerNumber + ") " + tigerSigned + " " + tigerSigned + "$"
    if let trade = regexFirst(line, inline) {
        return try tigerPurchase(ticker: trade[1], date: trade[2], time: trade[3], shares: trade[4],
            price: trade[5], gross: trade[6], fees: [trade[7], trade[8], trade[9]])
    }
    let reordered = "^" + tigerSymbolGroup + " [A-Z]{2} " + tigerOldAmounts + " Commission: -(" + tigerNumber +
        ") -(" + tigerNumber + ") " + tigerSigned + " " + tigerSigned + " (" + tigerDay +
        ") *Platform Fee: -(" + tigerNumber + ")" + tigerLocalTime + " GMT[+-][0-9]{1,2}$"
    if let trade = regexFirst(line, reordered) {
        return try tigerPurchase(ticker: trade[1], date: trade[7], time: trade[9], shares: trade[2],
            price: trade[3], gross: trade[4], fees: [trade[5], trade[6], trade[8]])
    }
    return nil
}

private func tigerSplitTrade(_ rows: [String]) throws -> TigerBooking {
    let pattern = "^" + tigerSymbolGroup + " [A-Z]{2}(?: [A-Z]+ Open)? " + tigerOldAmounts +
        "(?: " + tigerNumber + ")? -(" + tigerNumber + ")(?: [0-9]{4}-[0-9]{2}-)? *Platform Fee: -?(" +
        tigerNumber + ") " + tigerSigned + " " + tigerSigned + tigerLocalTime + "(?: .*)?$"
    guard rows.count >= 3, let day = regexFirst(rows[0], "^Commission: (" + tigerDay + ")$"),
          let trade = regexFirst(rows[1], pattern),
          let platform = regexFirst(rows[2], "^-(" + tigerNumber + ") GMT[+-][0-9]{1,2}(?: [0-9]{2})?$") else {
        throw tigerError("Der Auszug enthält eine noch nicht belegte umgebrochene Handelszeile.")
    }
    return try tigerPurchase(ticker: trade[1], date: day[1], time: trade[7], shares: trade[2],
        price: trade[3], gross: trade[4], fees: [platform[1], trade[5], trade[6]])
}

private func tigerLateTrade(_ rows: [String]) throws -> TigerBooking {
    let gross = "^[A-Z]{2} [A-Z]+ Open (" + tigerNumber + ") (" + tigerNumber + ") (" + tigerNumber +
        ") (0(?:\\.0+)?) Commission: [0-9]{4}-$"
    let commission = "^-(" + tigerNumber + ") " + tigerSigned + " " + tigerSigned +
        tigerLocalTime + " US USD$"
    guard rows.count == 8, let fee = regexFirst(rows[1], "^-(" + tigerNumber + ") (" + tigerDay + ")$"),
          let trade = regexFirst(rows[3], gross), let commission = regexFirst(rows[4], commission),
          let symbol = regexFirst(rows[5], "^\\(" + tigerSymbolGroup + "\\) [0-9]{2}-[0-9]{2}$"),
          rows[6] == "Platform Fee: /Eastern",
          let platform = regexFirst(rows[7], "^-(" + tigerNumber + ")$") else {
        throw tigerError("Spalten des umgebrochenen Kaufs sind nicht eindeutig.")
    }
    guard try tigerValue(trade[1], precision: 8) < 10 else {
        throw tigerError("Das Originallayout kann mehrstellige Stückzahlen nicht eindeutig belegen.")
    }
    var booking = try tigerPurchase(ticker: symbol[1], date: fee[2], time: commission[2], shares: trade[1],
                                   price: trade[2], gross: trade[3], fees: [platform[1], commission[1], fee[1]])
    booking.printedSecurityName = rows[2]
    return booking
}

private func tigerPurchase(ticker: String, date: String, time: String, shares: String, price: String, gross: String,
                           fees: [String]) throws -> TigerBooking {
    let quantity = try tigerValue(shares, precision: 8)
    let price = try tigerValue(price, precision: 10)
    let gross = try tigerValue(gross)
    let costs = try fees.map { try tigerValue($0) }
    guard quantity > 0, price > 0, rounded(quantity * price) == gross else {
        throw tigerError("Ausführungspreis, Stückzahl und Bruttobetrag stimmen nicht überein.")
    }
    return TigerBooking(type: "BUY", date: try importDate(date + "T" + time), amount: gross + costs.reduce(0, +),
        shares: decimalString(quantity), ticker: ticker, units: costs.map { tigerUnit("FEE", $0) })
}
