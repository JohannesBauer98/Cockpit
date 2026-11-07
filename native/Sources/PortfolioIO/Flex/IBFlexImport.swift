import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Standalone Swift implementation based on IBFlexStatementExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

public func parseIBFlexXML(_ text: String, context: ImportContext,
                           statementDestinations: [String: IBFlexStatementDestination] = [:]) -> ImportPreview {
    var result = ImportPreview(source: "Interactive Brokers Flex")
    do {
        let scopes = try ibFlexStatementScopes(text)
        if scopes.count == 1 && statementDestinations.isEmpty {
            guard scopes[0].accountIDs.count <= 1 else {
                throw PortfolioIOError.invalid("Mehrere IB-Konten im Bericht; pro Import genau ein Konto exportieren")
            }
            return parseIBFlexStatement(scopes[0], context: context, mapped: false)
        }
        guard scopes.count > 1, !statementDestinations.isEmpty else {
            throw PortfolioIOError.invalid("IB Flex: assign a separate destination for each source account.")
        }
        let sources = try ibFlexSourceAccounts(scopes)
        guard Set(sources.map(\.id)) == Set(statementDestinations.keys) else {
            throw PortfolioIOError.invalid("IB Flex: the source accounts do not match the selected destinations.")
        }
        var accountIDs: Set<String> = [], portfolioIDs: Set<String> = []
        for source in sources {
            let target = statementDestinations[source.id]!
            guard Set(source.currencies) == Set(target.accounts.keys),
                  target.accounts.allSatisfy({ currency, account in
                      account.currency == currency && account.retired != true && !account.id.isEmpty && accountIDs.insert(account.id).inserted
                  }) else {
                throw PortfolioIOError.invalid("IB Flex: choose a distinct active destination for every source account and currency.")
            }
            if let portfolio = target.portfolio {
                guard portfolio.retired != true, !portfolio.id.isEmpty, portfolioIDs.insert(portfolio.id).inserted else {
                    throw PortfolioIOError.invalid("IB Flex: choose separate active securities accounts for different sources.")
                }
            }
        }
        for (scope, source) in zip(scopes, sources) {
            let target = statementDestinations[source.id]!
            var scopedContext = context
            scopedContext.accountId = ""
            scopedContext.accountCurrency = nil
            scopedContext.portfolioId = target.portfolio?.id
            scopedContext.currencyAccountIds = target.accounts.mapValues(\.id)
            scopedContext.existingSecurities += result.securities
            let preview = parseIBFlexStatement(scope, context: scopedContext, mapped: true)
            result.warnings += preview.warnings
            result.errors += preview.errors.map { "\(source.id): \($0)" }
            if preview.errors.isEmpty {
                result.transactions += preview.transactions
                result.securities += preview.securities
            }
        }
        if !result.errors.isEmpty { result.transactions = []; result.securities = [] }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}

private func parseIBFlexStatement(_ scope: IBFlexStatementScope, context: ImportContext, mapped: Bool) -> ImportPreview {
    var result = ImportPreview(source: "Interactive Brokers Flex")
    let rows = scope.rows
    func destination(_ currency: String) throws -> ImportContext {
        guard mapped else { return context }
        guard let id = context.currencyAccountIds[currency] else {
            throw PortfolioIOError.invalid("IB Flex: this booking currency has no destination.")
        }
        var routed = context
        routed.accountId = id
        routed.accountCurrency = currency
        return routed
    }
    do {
        let trades = rows["Trade"] ?? [], cash = rows["CashTransaction"] ?? [], actions = rows["CorporateAction"] ?? [], salesTaxes = rows["SalesTax"] ?? []
        let canceled = Set(trades.filter { $0["transactionType"] == "TradeCancel" }.compactMap { $0["origTransactionID"] }.filter { !["", "0", "N/A"].contains($0) })
        for name in IBFlexStatementScope.protectedTags where !(rows[name] ?? []).isEmpty { result.errors.append("\(name): Dieser Abschnitt wird noch nicht unterstützt") }
        func money(_ text: String) throws -> String {
            let canonical = try importNumber(text, locale: "en", precision: 12)
            guard let input = Double(canonical), input.isFinite, abs(input) <= 1_000_000_000_000 else {
                throw PortfolioIOError.invalid("IB-Betrag liegt außerhalb des geprüften Bereichs")
            }
            // PP uses Math.abs(Math.round(signedDouble * 100)); ties go toward positive infinity.
            let scaled = input * 100
            let cents = scaled.rounded(.toNearestOrAwayFromZero)
            let magnitude = abs(scaled)
            let signed = input < 0 && magnitude - floor(magnitude) == 0.5 ? cents + 1 : cents
            return decimalString(Decimal(Int64(abs(signed))) / 100)
        }
        for (index, row) in trades.enumerated() {
            do {
                if regexFirst(row["levelOfDetail"] ?? "", "ASSET_SUMMARY|SYMBOL_SUMMARY|ORDER") != nil { result.warnings.append("Trade \(index + 1): Summenzeile übersprungen; nur Ausführungen werden gebucht"); continue }
                if row["transactionType"] == "TradeCancel" || canceled.contains(row["transactionID"] ?? "") { result.warnings.append("Trade \(index + 1): Stornierte Ausführung ausgeschlossen"); continue }
                if row["assetCategory"] == "CASH" { try appendIBCashTrade(row, context: context, result: &result); continue }
                guard ["STK", "ETF", "BOND", "OPT", "FUND", "WAR", "IOPT", "FOP"].contains(row["assetCategory"] ?? "") else { throw PortfolioIOError.invalid("Nicht unterstützte Assetklasse: \(row["assetCategory"] ?? "fehlt")") }
                guard let type = row["buySell"], ["BUY", "SELL"].contains(type) else { throw PortfolioIOError.invalid("Nicht unterstützte Buchungsart") }
                let code = try importCurrency(row["currency"] ?? ""), feeCurrency = try importCurrency(row["ibCommissionCurrency"] ?? code)
                let fees = try money(row["ibCommission"] ?? "0"), taxes = try money(row["taxes"] ?? "0"), amount = try money(row["netCash"] ?? row["cost"] ?? "")
                guard fees == "0" || feeCurrency == code else { throw PortfolioIOError.invalid("Provision in anderer Währung benötigt eine belegte Umrechnung") }
                guard amount != "0" else { throw PortfolioIOError.invalid("Netto-Betrag ist null") }
                let quantity = try importNumber(row["quantity"] ?? "", locale: "en"), multiplier = try importNumber(row["multiplier"].flatMap { $0.isEmpty ? nil : $0 } ?? "1", locale: "en")
                let shares = decimalString(abs(decimalValue(quantity)) * decimalValue(multiplier))
                let date = try ibExecutionDate(row)
                let isin = row["isin"].flatMap { $0.isEmpty ? nil : $0 } ?? (row["securityIDType"] == "ISIN" ? row["securityID"] : nil)
                let security = try importSecurity(&result, context, name: row["description"], isin: isin, ticker: row["symbol"], currency: code)
                var units: [TransactionUnit] = []; if fees != "0" { units.append(TransactionUnit(type: "FEE", amount: fees, currency: code)) }; if taxes != "0" { units.append(TransactionUnit(type: "TAX", amount: taxes, currency: code)) }
                let note = [row["description"], row["tradeID"].map { "Trade-ID: " + $0 }, row["transactionID"].map { "IB-ID: " + $0 }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " | ")
                try appendImportTransaction(&result, try destination(code), type: type, date: date, amount: amount, currency: code, shares: shares, securityID: security.id, units: units, note: note)
            } catch { result.errors.append("Trade \(index + 1): \(error.localizedDescription)") }
        }
        for (index, row) in cash.enumerated() {
            do {
                if let detail = row["levelOfDetail"], !detail.isEmpty && detail != "DETAIL" { result.warnings.append("Cash \(index + 1): Summenzeile ausgeschlossen"); continue }
                let signed = decimalValue(try importNumber(row["amount"] ?? "", locale: "en", precision: 12)), code = try importCurrency(row["currency"] ?? ""), amount = decimalString(rounded(abs(signed))), rawType = row["type"] ?? "", type: String
                if ["Deposits", "Deposits & Withdrawals", "Deposits/Withdrawals"].contains(rawType) { type = signed < 0 ? "REMOVAL" : "DEPOSIT" }
                else if ["Dividends", "Payment In Lieu Of Dividends"].contains(rawType) { guard signed >= 0 else { throw PortfolioIOError.invalid("Negative Dividendenkorrektur benötigt Originalzuordnung") }; type = "DIVIDENDS" }
                else if ["Withholding Tax", "Other Taxes"].contains(rawType) { type = signed < 0 ? "TAXES" : "TAX_REFUND" }
                else if rawType.localizedCaseInsensitiveContains("Interest") { type = signed < 0 ? "INTEREST_CHARGE" : "INTEREST" }
                else if ["Management Fees", "Advisor Fees", "Other Fees", "Commission Adjustments"].contains(rawType) { type = signed < 0 ? "FEES" : "FEES_REFUND" }
                else { throw PortfolioIOError.invalid("Cash-Typ \(rawType) wird nicht unterstützt") }
                let date = try importDate(row["reportDate"].flatMap { $0.isEmpty ? nil : $0 } ?? row["dateTime"] ?? "")
                let isin = row["isin"].flatMap { $0.isEmpty ? nil : $0 }, symbol = row["symbol"].flatMap { $0.isEmpty ? nil : $0 }
                let security = isin != nil || symbol != nil ? try importSecurity(&result, context, name: symbol ?? row["description"], isin: isin, ticker: symbol, currency: code) : nil
                try appendImportTransaction(&result, try destination(code), type: type, date: date, amount: amount, currency: code, securityID: security?.id, note: row["description"])
            } catch { result.errors.append("Cash \(index + 1): \(error.localizedDescription)") }
        }
        for dividend in result.transactions.filter({ $0.type == "DIVIDENDS" && $0.securityId != nil }) {
            let taxes = result.transactions.filter { $0.type == "TAXES" && $0.securityId == dividend.securityId && $0.currency == dividend.currency && $0.date.prefix(10) == dividend.date.prefix(10) }
            let peers = result.transactions.filter { $0.type == "DIVIDENDS" && $0.securityId == dividend.securityId && $0.date.prefix(10) == dividend.date.prefix(10) }
            if taxes.count == 1 && peers.count == 1, let tax = taxes.first, let index = result.transactions.firstIndex(where: { $0.id == dividend.id }) {
                let net = decimalValue(dividend.amount) - decimalValue(tax.amount)
                guard net >= 0 else { result.errors.append("Quellensteuer übersteigt Dividende"); continue }
                result.transactions[index].amount = decimalString(net); result.transactions[index].units.append(TransactionUnit(type: "TAX", amount: tax.amount, currency: tax.currency)); result.transactions.removeAll { $0.id == tax.id }
            } else if !taxes.isEmpty { result.warnings.append("Mehrdeutige Dividenden-/Steuerzuordnung bleibt als getrennte Buchungen erhalten") }
        }
        for (index, row) in actions.enumerated() {
            do {
                guard ["STK", "ETF", "BOND"].contains(row["assetCategory"] ?? "") else { throw PortfolioIOError.invalid("Kapitalmaßnahme: Assetklasse benötigt eigene Regeln") }
                let proceeds = decimalValue(try importNumber(row["proceeds"] ?? "", locale: "en", precision: 2))
                guard proceeds >= 0 else { throw PortfolioIOError.invalid("Negativer Kapitalmaßnahmenbetrag benötigt Originalzuordnung") }
                let signed = decimalValue(try importNumber(row["quantity"] ?? "", locale: "en"))
                guard signed != 0 else { throw PortfolioIOError.invalid("Kapitalmaßnahme ohne Stückzahl benötigt eigene Regeln") }
                let type = proceeds == 0 ? (signed > 0 ? "DELIVERY_INBOUND" : "DELIVERY_OUTBOUND") : (signed > 0 ? "BUY" : "SELL")
                let code = try importCurrency(row["currency"] ?? ""), date = try importDate(row["reportDate"] ?? "")
                let isin = row["isin"].flatMap { $0.isEmpty ? nil : $0 } ?? (row["securityIDType"] == "ISIN" ? row["securityID"] : nil)
                let security = try importSecurity(&result, context, name: row["description"], isin: isin, ticker: row["symbol"], currency: code)
                try appendImportTransaction(&result, try destination(code), type: type, date: date, amount: decimalString(proceeds), currency: code, shares: decimalString(abs(signed)), securityID: security.id, note: row["description"])
            } catch { result.errors.append("CorporateAction \(index + 1): \(error.localizedDescription)") }
        }
        for (index, row) in salesTaxes.enumerated() {
            do {
                guard row["accountId"] != "-" else { throw PortfolioIOError.invalid("Umsatzsteuer ohne Konto benötigt Zuordnung") }
                let value = decimalValue(try importNumber(row["salesTax"] ?? "", locale: "en", precision: 12)), code = try importCurrency(row["currency"] ?? ""), date = try importDate(row["date"] ?? "")
                let note = [row["taxableDescription"], row["taxableTransactionID"].map { "Tax-Transaction-ID: " + $0 }, row["transactionID"].map { "Transaction-ID: " + $0 }].compactMap { $0 }.joined(separator: " | ")
                try appendImportTransaction(&result, try destination(code), type: value < 0 ? "TAXES" : "TAX_REFUND", date: date, amount: decimalString(rounded(abs(value))), currency: code, note: note)
            } catch { result.errors.append("SalesTax \(index + 1): \(error.localizedDescription)") }
        }
        if trades.isEmpty && cash.isEmpty && actions.isEmpty && salesTaxes.isEmpty { result.errors.append("Keine unterstützten Buchungsabschnitte") }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}
