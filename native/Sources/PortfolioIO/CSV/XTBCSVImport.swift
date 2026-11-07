import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Transaction rules based on XTBCSVExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

public func parseXTBCSV(_ data: Data, filename: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "XTB (CSV)")
    do {
        guard data.count <= 10 * 1024 * 1024 else {
            throw PortfolioIOError.invalid("XTB: CSV-Datei überschreitet 10 MB")
        }
        guard let match = regexFirst(filename, "^([A-Z]{3})_.*\\.csv$", options: .caseInsensitive),
              csvFXCurrencies.contains(match[1].uppercased()) else {
            throw PortfolioIOError.invalid("XTB: Kontowährung im Dateinamen fehlt (z. B. EUR_Konto.csv)")
        }
        let currency = match[1].uppercased()
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == currency else {
            throw PortfolioIOError.invalid("XTB: Zielkonto in \(currency) erforderlich")
        }
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1250) else {
            throw PortfolioIOError.invalid("XTB: CSV-Datei muss in UTF-8 oder Windows-1250 kodiert sein")
        }
        let table = try readCSV(text, delimiter: ";")
        guard table.count >= 5, table[0].first == "Account number", table[1].first == "Cash Operations",
              let columns = XTBColumns(table[4]) else {
            throw PortfolioIOError.invalid("XTB: kein unterstützter Cash-Operations-Export")
        }
        let rows = try table.dropFirst(5).enumerated().compactMap { offset, fields -> XTBRow? in
            guard fields.first != "Total" else { return nil }
            do {
                return try XTBRow(fields: fields, columns: columns)
            } catch {
                throw PortfolioIOError.invalid("XTB-Zeile \(offset + 6): \(error.localizedDescription)")
            }
        }
        guard Set(rows.map(\.id)).count == rows.count else {
            throw PortfolioIOError.invalid("XTB: Doppelte Buchungskennung im Export")
        }
        let pairs = try xtbPairRows(rows)
        if !pairs.transfers.isEmpty {
            result.warnings.append("XTB: \(pairs.transfers.count / 2) interne Transferpaare im selben Export ausgelassen.")
        }
        for (index, row) in rows.enumerated() where !pairs.transfers.contains(index) && !pairs.taxes.contains(index) {
            let securitiesBeforeRow = result.securities.count
            do {
                try appendXTBRow(row, interestTax: pairs.interest[index].map { rows[$0] },
                                 currency: currency, context: context, result: &result)
            } catch {
                result.securities.removeLast(result.securities.count - securitiesBeforeRow)
                result.errors.append("XTB-ID \(row.id): \(error.localizedDescription)")
            }
        }
    } catch {
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct XTBColumns {
    let instrument: Int
    let ticker: Int
    let time: Int
    let amount: Int
    let id: Int
    let comment: Int
    let count: Int

    init?(_ fields: [String]) {
        let header = fields.map { $0.trimmingCharacters(in: .whitespaces) }
        switch header {
        case ["Type", "Instrument", "Ticker", "Category", "Time", "Amount", "ID", "Comment", "Product", "Position ID"]:
            (instrument, ticker, time, amount, id, comment) = (1, 2, 4, 5, 6, 7)
        case ["Type", "Ticker", "Instrument", "Time", "Amount", "ID", "Comment", "Product"]:
            (instrument, ticker, time, amount, id, comment) = (2, 1, 3, 4, 5, 6)
        default:
            return nil
        }
        count = header.count
    }
}

private struct XTBRow {
    let type: String
    let instrument: String
    let ticker: String
    let date: String
    let amount: Decimal
    let id: String
    let comment: String

    init(fields: [String], columns: XTBColumns) throws {
        guard fields.count == columns.count else { throw PortfolioIOError.invalid("Falsche Spaltenanzahl") }
        let row = fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        (type, instrument, ticker, id, comment) =
            (row[0], row[columns.instrument], row[columns.ticker], row[columns.id], row[columns.comment])
        guard !id.isEmpty else { throw PortfolioIOError.invalid("Buchungskennung fehlt") }
        let time = row[columns.time]
        guard regexFirst(time, "^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$") != nil else {
            throw PortfolioIOError.invalid("Zeitstempel fehlt oder ist ungültig")
        }
        date = try importDate(time)
        amount = try xtbScaled(row[columns.amount], scale: 2)
    }
}

private func xtbScaled(_ text: String, scale: Int) throws -> Decimal {
    let normalized = text.replacingOccurrences(of: ",", with: ".")
    guard regexFirst(normalized, "^[+-]?[0-9]+(?:\\.[0-9]{1,16})?$") != nil else {
        throw PortfolioIOError.invalid("Ungültiger XTB-Betrag oder ungültige Stückzahl")
    }
    let value = decimalValue(normalized)
    let limit = scale == 2 ? Decimal(92_233_720_368_547_758) : Decimal(92_233_720_368)
    guard !value.isNaN, abs(value) <= limit else {
        throw PortfolioIOError.invalid("XTB-Zahl liegt außerhalb des Buchungsbereichs")
    }
    let absolute = rounded(abs(value), scale: scale)
    return value < 0 ? -absolute : absolute
}

private struct XTBPairKey: Hashable {
    var date: String
    var comment: String
    var type: String
    var amount: Decimal
}

private func xtbPairRows(_ rows: [XTBRow]) throws
    -> (interest: [Int: Int], taxes: Set<Int>, transfers: Set<Int>) {
    var taxableInterest: [XTBPairKey: [Int]] = [:]
    var taxRows: [XTBPairKey: [Int]] = [:]
    var transferRows: [XTBPairKey: [Int]] = [:]
    for (index, row) in rows.enumerated() {
        switch row.type {
        case "Free funds interest":
            let taxNote = row.comment.replacingOccurrences(of: "Interest ", with: "Interest Tax ")
            taxableInterest[XTBPairKey(date: String(row.date.prefix(10)), comment: taxNote,
                                       type: "", amount: 0), default: []].append(index)
        case "Free funds interest tax":
            taxRows[XTBPairKey(date: String(row.date.prefix(10)), comment: row.comment,
                               type: "", amount: 0), default: []].append(index)
        case "Transfer", "Subaccount transfer":
            transferRows[XTBPairKey(date: row.date, comment: row.comment,
                                    type: row.type, amount: abs(row.amount)), default: []].append(index)
        default:
            break
        }
    }
    var interest: [Int: Int] = [:]
    var taxes: Set<Int> = []
    for (key, candidates) in taxableInterest {
        guard let matches = taxRows[key] else { continue }
        guard candidates.count == 1, matches.count == 1, let charge = matches.first,
              rows[charge].amount <= 0 else {
            throw PortfolioIOError.invalid("XTB: Zinssteuer lässt sich nicht eindeutig zuordnen")
        }
        interest[candidates[0]] = charge
        taxes.insert(charge)
    }
    var transfers: Set<Int> = []
    for candidates in transferRows.values {
        guard candidates.count == 2, rows[candidates[0]].amount != 0,
              rows[candidates[0]].amount == -rows[candidates[1]].amount else {
            throw PortfolioIOError.invalid("XTB: interner Transfer ohne eindeutige Gegenbuchung")
        }
        transfers.formUnion(candidates)
    }
    return (interest, taxes, transfers)
}

private func appendXTBRow(_ row: XTBRow, interestTax: XTBRow?, currency: String,
                          context: ImportContext, result: inout ImportPreview) throws {
    let type: String
    let hasSecurity: Bool
    var shares = "0"
    var note = "\(row.comment) (XTB ID: \(row.id))"
    switch row.type {
    case "Stock purchase", "Stock sale", "Stock sell":
        type = row.type == "Stock purchase" ? "BUY" : "SELL"
        guard let trade = regexFirst(row.comment, "^(?:OPEN BUY|CLOSE (?:BUY|SELL)) ([0-9]+(?:\\.[0-9]+)?)(?:/[0-9]+(?:\\.[0-9]+)?)? @ .*$") else {
            throw PortfolioIOError.invalid("Stückzahl des Geschäfts fehlt")
        }
        shares = decimalString(try xtbScaled(trade[1], scale: 8))
        hasSecurity = true
    case "Dividend", "Spinoff":
        type = "DIVIDENDS"
        hasSecurity = true
    case "Withholding tax", "Tax IFTT":
        type = "TAXES"
        hasSecurity = true
    case "Deposit", "Withdrawal", "Free funds interest", "Free funds interest tax":
        type = ["Deposit": "DEPOSIT", "Withdrawal": "REMOVAL", "Free funds interest": "INTEREST",
                "Free funds interest tax": "TAXES"][row.type]!
        hasSecurity = false
    case "Swap", "Close trade":
        type = row.amount > 0 ? "INTEREST" : "INTEREST_CHARGE"
        note = "\(row.instrument): \(note)"
        hasSecurity = false
    default:
        throw PortfolioIOError.invalid("Nicht unterstützter XTB-Buchungstyp: \(row.type)")
    }
    let debitTypes: Set<String> = ["BUY", "REMOVAL", "TAXES", "INTEREST_CHARGE"]
    guard debitTypes.contains(type) ? row.amount <= 0 : row.amount >= 0 else {
        throw PortfolioIOError.invalid("Vorzeichen passt nicht zur Buchungsart")
    }
    var securityID: String?
    if hasSecurity {
        guard !row.instrument.isEmpty, !row.ticker.isEmpty else {
            throw PortfolioIOError.invalid("Wertpapiername oder Börsenkürzel fehlt")
        }
        let security = try importSecurity(&result, context, name: row.instrument,
                                          ticker: row.ticker, currency: currency)
        guard security.currency == currency else {
            throw PortfolioIOError.invalid("Abweichende Wertpapierwährung ohne belegten Wechselkurs")
        }
        securityID = security.id
    }
    let tax = abs(interestTax?.amount ?? 0)
    guard tax <= abs(row.amount) else { throw PortfolioIOError.invalid("Zinssteuer übersteigt den Ertrag") }
    let units = interestTax == nil ? [] : [TransactionUnit(type: "TAX", amount: decimalString(tax), currency: currency)]
    try appendImportTransaction(&result, context, type: type, date: row.date,
                                amount: decimalString(abs(row.amount) - tax), currency: currency,
                                shares: shares, securityID: securityID, units: units, note: note)
}
