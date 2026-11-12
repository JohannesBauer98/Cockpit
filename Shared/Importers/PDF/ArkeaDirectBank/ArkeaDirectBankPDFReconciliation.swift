import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Batch reconciliation based on ArkeaDirectBankPDFExtractor.postProcessing in PP 0.90.0.
import Foundation
import PortfolioCore

private struct ArkeaTaxMatch: Hashable {
    let accountID: String
    let securityID: String
    let day: String
    let shares: String
    let currency: String
    let taxableAmount: String

    init(_ transaction: Transaction, accountID: String, taxableAmount: String) throws {
        guard let securityID = transaction.securityId, transaction.date.count >= 10 else {
            throw arkeaInvalid("Steuerabgleich benötigt einen eindeutigen Handelstag und Wertpapiertitel.")
        }
        self.accountID = accountID
        self.securityID = securityID
        self.day = String(transaction.date.prefix(10))
        self.shares = try importNumber(transaction.shares, locale: "en")
        self.currency = transaction.currency
        self.taxableAmount = try importNumber(taxableAmount, locale: "en", precision: 2)
    }
}

package func reconcileArkeaDirectBankImport(
    _ files: [ImportBatchFile], selection: ImportBatchSelection
) -> ImportBatchSelection {
    guard selection.preview.errors.isEmpty else { return selection }
    let chosen = files.filter { $0.preview.source == arkeaBankSource && selection.selectedFileIds.contains($0.id) }
    guard chosen.contains(where: { $0.preview.arkeaTaxBases != nil }) else { return selection }
    var output = selection
    do {
        let transactions = selection.preview.transactions
        let byID = Dictionary(uniqueKeysWithValues: transactions.enumerated().map { ($0.element.id, $0.offset) })
        let cashByCross = Dictionary(grouping: transactions.indices.filter {
            transactions[$0].ownerType == "account" && transactions[$0].crossEntryId != nil
        }, by: { transactions[$0].crossEntryId })
        var trades: [ArkeaTaxMatch: [(Int, Int)]] = [:]
        var taxes: [ArkeaTaxMatch: [Int]] = [:]
        for file in chosen {
            for (taxID, base) in file.preview.arkeaTaxBases ?? [:] {
                guard let index = byID[taxID], transactions[index].type == "TAXES",
                      transactions[index].ownerType == "account", transactions[index].units.isEmpty,
                      selection.transactionFileIds[taxID] == file.id, decimalValue(base) > 0 else {
                    throw arkeaInvalid("Zuordnung der Steuerbemessungsgrundlage ist unvollständig.")
                }
                let tax = transactions[index]
                let key = try ArkeaTaxMatch(tax, accountID: tax.ownerId, taxableAmount: base)
                taxes[key, default: []].append(index)
            }
            for trade in file.preview.transactions where trade.ownerType == "portfolio"
                && (trade.type == "BUY" || trade.type == "SELL")
            {
                guard let index = byID[trade.id], let cross = trade.crossEntryId,
                      let pair = cashByCross[cross], pair.count == 1, let cash = pair.first,
                      transactions[cash].type == trade.type, transactions[cash].currency == trade.currency,
                      transactions[cash].amount == trade.amount, selection.transactionFileIds[trade.id] == file.id,
                      selection.transactionFileIds[transactions[cash].id] == file.id else {
                    throw arkeaInvalid("Kauf oder Verkauf hat keine eindeutige Kontogegenbuchung.")
                }
                // Existing taxes or foreign currency units require separate validation.
                guard trade.units.allSatisfy({ $0.type == "FEE" && $0.currency == trade.currency && $0.forexCurrency == nil })
                else { continue }
                let costs = trade.units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
                let gross = decimalValue(trade.amount) + (trade.type == "BUY" ? -costs : costs)
                let key = try ArkeaTaxMatch(trade, accountID: transactions[cash].ownerId, taxableAmount: decimalString(gross))
                trades[key, default: []].append((index, cash))
            }
        }
        var removed: Set<String> = []
        var ambiguous = 0
        for (key, taxIndexes) in taxes {
            guard let candidates = trades[key] else { continue }
            guard candidates.count == 1, taxIndexes.count == 1 else {
                ambiguous += 1
                continue
            }
            let (tradeIndex, cashIndex) = candidates[0]
            let tax = transactions[taxIndexes[0]]
            var trade = transactions[tradeIndex]
            let levy = decimalValue(tax.amount)
            let net = decimalValue(trade.amount) + (trade.type == "BUY" ? levy : -levy)
            guard levy > 0, net > 0 else { throw arkeaInvalid("Steuerbetrag widerspricht dem zugehörigen Handelsbetrag.") }
            guard let tradeFile = selection.transactionFileIds[trade.id], let taxFile = selection.transactionFileIds[tax.id]
            else { throw arkeaInvalid("Quelldateien des Steuerabgleichs fehlen.") }
            trade.amount = decimalString(net)
            trade.units.append(TransactionUnit(type: "TAX", amount: tax.amount, currency: trade.currency))
            if let note = tax.note {
                trade.note = [trade.note, note].compactMap { $0 }.joined(separator: " | ")
            }
            output.preview.transactions[tradeIndex] = trade
            output.preview.transactions[cashIndex].amount = trade.amount
            output.preview.transactions[cashIndex].note = trade.note
            let sourceIDs: Set<String> = [tradeFile, taxFile]
            output.transactionSourceFileIds[trade.id] = sourceIDs
            output.transactionSourceFileIds[transactions[cashIndex].id] = sourceIDs
            removed.insert(tax.id)
        }
        output.preview.transactions.removeAll { removed.contains($0.id) }
        for id in removed {
            output.transactionFileIds.removeValue(forKey: id)
            output.transactionSourceFileIds.removeValue(forKey: id)
        }
        if !removed.isEmpty {
            output.preview.warnings.append("Arkéa Direct Bank: \(removed.count) Finanztransaktionssteuern wurden mit ihren zugehörigen Geschäften zusammengeführt.")
        }
        if ambiguous > 0 {
            output.preview.warnings.append("Arkéa Direct Bank: \(ambiguous) Steuerzuordnungen sind mehrdeutig. Die Buchungen bleiben getrennt.")
        }
        return output
    } catch {
        var failure = selection
        failure.preview.errors.append(error.localizedDescription)
        return failure
    }
}
