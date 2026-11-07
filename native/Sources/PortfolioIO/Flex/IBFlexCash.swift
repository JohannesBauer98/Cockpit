import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Standalone Swift implementation based on IBFlexStatementExtractor.buildCashTransaction in PP 0.90.0.
import Foundation
import PortfolioCore

func appendIBCashTrade(_ row: [String: String], context: ImportContext, result: inout ImportPreview) throws {
    guard let side = row["buySell"], ["BUY", "SELL"].contains(side) else { throw PortfolioIOError.invalid("Unbekannte FX-Ausführungsart") }
    let symbols = (row["symbol"] ?? "").components(separatedBy: ".")
    guard symbols.count == 2 else { throw PortfolioIOError.invalid("FX-Symbol benötigt zwei Währungen") }
    let first = try importCurrency(symbols[0]), second = try importCurrency(symbols[1])
    guard first != second else { throw PortfolioIOError.invalid("Währungswechsel benötigt zwei unterschiedliche Währungen") }
    let isSell = side == "SELL", sourceCurrency = isSell ? first : second, targetCurrency = isSell ? second : first
    func account(_ currency: String) throws -> String {
        if let id = context.currencyAccountIds[currency], !id.isEmpty { return id }
        if context.accountCurrency == currency, !context.accountId.isEmpty { return context.accountId }
        throw PortfolioIOError.invalid("Für \(currency) muss ein Zielkonto ausdrücklich zugeordnet werden")
    }
    let sourceID = try account(sourceCurrency), targetID = try account(targetCurrency)
    guard sourceID != targetID else { throw PortfolioIOError.invalid("Verschiedene Währungen dürfen nicht demselben Konto zugeordnet sein") }
    func money(_ text: String?) throws -> Decimal { rounded(abs(decimalValue(try importNumber(text ?? "", locale: "en", precision: 18)))) }
    let quantity = try money(row["quantity"]), value = try money(row["tradeMoney"]), source = isSell ? quantity : value, target = isSell ? value : quantity
    let quoted = decimalValue(try importNumber(row["tradePrice"] ?? "", locale: "en", precision: 12))
    guard source > 0, target > 0, quoted > 0 else { throw PortfolioIOError.invalid("FX-Ausführung benötigt positive Beträge und Kurs") }
    let rate = isSell ? rounded(1 / quoted, scale: 10) : quoted
    guard abs(rounded(target * rate) - source) <= Decimal(string: "0.01")! else { throw PortfolioIOError.invalid("FX-Beträge widersprechen dem Ausführungskurs") }
    let date = try ibExecutionDate(row), pairID = UUID().uuidString.lowercased()
    let note = [row["symbol"], row["tradeID"].map { "Trade-ID: " + $0 }, row["transactionID"].map { "IB-ID: " + $0 }].compactMap { $0 }.joined(separator: " | ")
    var transactions = [
        Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: sourceID, type: "TRANSFER_OUT", date: date, amount: decimalString(source), currency: sourceCurrency, shares: "0", note: note, crossEntryId: pairID, units: [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(source), currency: sourceCurrency, forexAmount: decimalString(target), forexCurrency: targetCurrency, exchangeRate: decimalString(rate))]),
        Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: targetID, type: "TRANSFER_IN", date: date, amount: decimalString(target), currency: targetCurrency, shares: "0", note: note, crossEntryId: pairID)
    ]
    for (field, type, currencyField) in [("ibCommission", "FEES", "ibCommissionCurrency"), ("taxes", "TAXES", "currency")] {
        let amount = try money(row[field] ?? "0")
        if amount != 0 {
            let currency = try importCurrency(row[currencyField] ?? ""), id = try account(currency)
            guard (id != sourceID || currency == sourceCurrency) && (id != targetID || currency == targetCurrency) else { throw PortfolioIOError.invalid("Gebührenkonto ist widersprüchlich zugeordnet") }
            transactions.append(Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: id, type: type, date: date, amount: decimalString(amount), currency: currency, shares: "0", note: note))
        }
    }
    result.transactions += transactions
}

func ibExecutionDate(_ row: [String: String]) throws -> String {
    if let day = row["tradeDate"], !day.isEmpty {
        if let time = row["tradeTime"], !time.isEmpty { return try importDate(day + ";" + time) }
        if day.count == 8, let timestamp = row["dateTime"], timestamp.hasPrefix(day) { return try importDate(timestamp) }
        return try importDate(day)
    }
    return try importDate(row["dateTime"] ?? row["reportDate"] ?? "")
}
