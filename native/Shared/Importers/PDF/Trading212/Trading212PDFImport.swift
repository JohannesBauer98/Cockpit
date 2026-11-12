import ImportKit
import Foundation
import PortfolioCore

private let trading212Source = "Trading 212"
private let trading212Number = #"[+-]?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]+)?"#
private let trading212Trade = #"^([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?) ([A-Z]{2}[A-Z0-9]{9}[0-9]) ([A-Z]{3}) ([0-9]+) (Kaufen|Verkaufen) (\S+) (\S+) (\S+) Market OTC Reguläre Zeiten (\S+) ([A-Z]{3}) - - (\S+) (\S+)(?: (\S+))?$"#

private struct Trading212Cash {
    let type: String
    let date: String
    let amount: Decimal
    let currency: String
    var securityID: String?
    var tax: Decimal = 0
    var note: String?
}

func isTrading212Document(_ raw: String) -> Bool {
    raw.contains("Trading 212 Invest") && raw.contains("Aktivitätsauszug")
}

func parseTrading212PDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var preview = ImportPreview(source: trading212Source)
    let lines = raw.split(whereSeparator: \.isNewline).map {
        $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    var section = ""
    var orders: Set<String> = []
    var cash: [Trading212Cash] = []
    var conversions = 0
    do {
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("Invest-Konto - ") || line.hasPrefix("CFD-Konto - ") { section = line }
            if line == "Dividenden", section == "Invest-Konto - Transaktionen und Dividenden" {
                guard lines.dropFirst(index + 1).prefix(3).contains("Keine Daten verfügbar") else {
                    throw trading212Error("Für die ausgewiesenen Dividenden fehlt ein geprüftes Buchungsformat.")
                }
            }
            guard let dated = regexFirst(line, #"^([0-9]{4}-[0-9]{2}-[0-9]{2}) (.*)$"#) else { continue }
            guard let row = regexFirst(dated[2], #"^([0-9]{2}:[0-9]{2}:[0-9]{2}) (.+)$"#) else {
                throw trading212Error("Eine datierte Zeile enthält keine eindeutige Uhrzeit.")
            }
            let date = try importDate(dated[1] + "T" + row[1])
            if section == "Invest-Konto - ausgeführte Aufträge",
               let trade = regexFirst(row[2], trading212Trade) {
                if let refund = try appendTrading212Trade(trade, date: date, orders: &orders,
                                                          preview: &preview, context: context) {
                    cash.append(refund)
                }
            } else if section == "Invest-Konto - Transaktionen und Dividenden",
                      let booking = try trading212Cash(row[2], date: date) {
                cash.append(booking)
            } else if section == "Invest-Konto - Transaktionen und Dividenden",
                      try isTrading212Conversion(row[2]) {
                conversions += 1
            } else {
                throw trading212Error("Unbekannte Buchungszeile vom \(date).")
            }
        }
        for type in ["TAX_REFUND", "INTEREST", "DEPOSIT", "REMOVAL"] {
            for row in cash where row.type == type {
                let units = row.tax == 0 ? [] : [
                    TransactionUnit(type: "TAX", amount: decimalString(row.tax), currency: row.currency)
                ]
                try appendImportTransaction(&preview, context, type: type, date: row.date,
                    amount: decimalString(row.amount), currency: row.currency, securityID: row.securityID,
                    units: units, note: row.note)
            }
        }
        guard !preview.transactions.isEmpty else { throw trading212Error("Keine importierbaren Buchungen gefunden.") }
        if conversions > 0 {
            preview.warnings.append("Währungsumtausch und Nullgebühren aus \(conversions) Zeilen werden separat abgeglichen.")
        }
        return preview
    } catch {
        var rejected = ImportPreview(source: trading212Source)
        rejected.errors = [error.localizedDescription]
        return rejected
    }
}

private func appendTrading212Trade(_ row: [String], date: String, orders: inout Set<String>,
                                   preview: inout ImportPreview, context: ImportContext) throws -> Trading212Cash? {
    let currency = row[10]
    let shares = try trading212Value(row[6], precision: 8)
    let price = try trading212Value(row[7], precision: 8)
    let executionValue = try trading212Value(row[8], precision: 8)
    let gross = try trading212Value(row[12])
    let tax = try trading212Value(row[13].isEmpty || row[13] == "-" ? "0" : row[13])
    let isBuy = row[5] == "Kaufen"
    guard orders.insert(row[4]).inserted, row[3] == currency,
          try trading212Value(row[9], precision: 8) == 1,
          shares > 0, price > 0, gross > 0, rounded(shares * price) == gross,
          rounded(executionValue) == gross,
          row[11] == "-" || regexFirst(row[11], "^" + trading212Number + "$") != nil,
          !isBuy || tax == 0, gross + min(tax, 0) > 0 else {
        throw trading212Error("Auftrag \(row[4]) enthält widersprüchliche Beträge, Gebühren oder Währungen.")
    }
    let security = try importSecurity(&preview, context, name: nil, isin: row[2], ticker: row[1], currency: currency)
    guard security.isin == nil || security.isin == row[2] else {
        throw trading212Error("Wertpapierkennung und vorhandener Ticker widersprechen sich.")
    }
    let note = "Auftrags-ID-Nr.: " + row[4]
    let units = tax < 0 ? [TransactionUnit(type: "TAX", amount: decimalString(-tax), currency: currency)] : []
    try appendImportTransaction(&preview, context, type: isBuy ? "BUY" : "SELL", date: date,
        amount: decimalString(gross + min(tax, 0)), currency: currency, shares: decimalString(shares),
        securityID: security.id, units: units, note: note)
    return tax > 0 ? Trading212Cash(type: "TAX_REFUND", date: date, amount: tax, currency: currency,
                                   securityID: security.id, note: note) : nil
}

private func trading212Cash(_ text: String, date: String) throws -> Trading212Cash? {
    if let row = regexFirst(text, #"^Verzinsung von Geld ([A-Z]{3}) (\S+) (\S+) €(\S+) (\S+)$"#) {
        let gross = try trading212Value(row[2])
        let deduction = try trading212Value(row[3])
        let net = try trading212Value(row[5])
        guard row[1] == "EUR", net > 0, deduction <= 0,
              try deduction == trading212Value(row[4]), gross + deduction == net else {
            throw trading212Error("Die Zinsabrechnung enthält widersprüchliche Beträge.")
        }
        return Trading212Cash(type: "INTEREST", date: date, amount: net, currency: row[1], tax: -deduction)
    }
    if let row = regexFirst(text, #"^(.*Bankeinzahlung|Kartenkauf) ([A-Z]{3}) (\S+) (?:- - (\S+)|€(\S+))$"#) {
        let amount = try trading212Value(row[3])
        let isRemoval = row[1] == "Kartenkauf"
        guard try amount == trading212Value(row[4].isEmpty ? row[5] : row[4]),
              row[5].isEmpty || row[2] == "EUR", isRemoval ? amount < 0 : amount > 0 else {
            throw trading212Error("Die Kontobuchung enthält widersprüchliche Beträge.")
        }
        return Trading212Cash(type: isRemoval ? "REMOVAL" : "DEPOSIT", date: date, amount: abs(amount),
                              currency: row[2], note: row[1])
    }
    return nil
}

private func isTrading212Conversion(_ text: String) throws -> Bool {
    guard let row = regexFirst(text, #"^Währungsumtausch(gebühr)? ([A-Z]{3}) (\S+) €(\S+)$"#) else { return false }
    let amount = try trading212Value(row[3])
    let equivalent = try trading212Value(row[4])
    return row[1].isEmpty ? amount != 0 && (amount > 0) == (equivalent > 0) && equivalent != 0
        : amount == 0 && equivalent == 0
}

private func trading212Value(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "en", precision: precision))
}

private func trading212Error(_ message: String) -> PortfolioIOError {
    .invalid("\(trading212Source): \(message)")
}
