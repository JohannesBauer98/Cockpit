import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func parseSBrokerSaleTaxAdjustment(_ text: String, context: ImportContext) throws -> ImportPreview {
    let separators = regexMatches(text, "^Steuerausgleich nach § 43a(?: Abs\\. 3 Satz 2)? EStG:$", options: .anchorsMatchLines)
    guard separators.count == 1 else { throw PortfolioIOError.invalid("S Broker: unrecognized tax adjustment header.") }
    let parts = text.components(separatedBy: separators[0][0])
    guard parts.count == 2 else { throw PortfolioIOError.invalid("S Broker: multiple sale tax adjustments.") }
    let saleRows = regexMatches(parts[0], "^Wert Konto-Nr\\. Betrag zu Ihren Gunsten\\n(\(pdfDay)) ([0-9/]+) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let refundRows = regexMatches(parts[1], "^Wert Konto-Nr\\. Abrechnungs-Nr\\. Betrag zu Ihren Gunsten\\n(\(pdfDay)) ([0-9/]+) [0-9]+ ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard saleRows.count == 1, refundRows.count == 1 else {
        throw PortfolioIOError.invalid("S Broker: the sale and tax adjustment need one cash settlement each.")
    }
    let saleRow = saleRows[0], refundRow = refundRows[0]
    guard saleRow[3] == "EUR", refundRow[3] == saleRow[3] else {
        throw PortfolioIOError.invalid("S Broker: the separate sale tax adjustment needs verified EUR settlements.")
    }
    var refundContext = context
    let separateAccount = saleRow[2] != refundRow[2]
    if separateAccount {
        guard let target = context.pdfTransferAccount, !target.id.isEmpty, target.id != context.accountId,
              target.currency == refundRow[3], target.retired != true else {
            throw PortfolioIOError.invalid("S Broker: the sale and tax refund name different accounts. Select the refund's counterpart account in the same currency.")
        }
        refundContext.accountId = target.id
        refundContext.accountCurrency = target.currency
    }
    let components = regexMatches(parts[1], "^(Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard (2...3).contains(components.count), Set(components.map { $0[1] }).count == components.count,
          components.contains(where: { $0[1] == "Kapitalertragsteuer" }),
          components.contains(where: { $0[1] == "Solidaritätszuschlag" }),
          components.allSatisfy({ $0[2] == refundRow[3] }) else {
        throw PortfolioIOError.invalid("S Broker: the separate tax adjustment has an incomplete breakdown.")
    }
    let amount = try importNumber(refundRow[4], locale: "de", precision: 2)
    let sum = try components.reduce(Decimal.zero) { try $0 + decimalValue(importNumber($1[3], locale: "de", precision: 2)) }
    guard decimalValue(amount) > 0, decimalValue(amount) == sum else {
        throw PortfolioIOError.invalid("S Broker: the separate tax adjustment does not match its printed components.")
    }
    var result = parseSBrokerPDF(parts[0], context: context)
    guard result.errors.isEmpty, result.transactions.count == 2,
          let sale = result.transactions.first(where: { $0.ownerType == "portfolio" && $0.type == "SELL" }) else {
        throw PortfolioIOError.invalid("S Broker: the sale must reconcile before importing the tax adjustment.")
    }
    let references = Set(regexMatches(text, "^[0-9/]+ ([0-9]{5,})(?: [0-9]+)?(?: DEPOTNUMMER=.*)?$", options: .anchorsMatchLines).map { $0[1] })
    guard references.count <= 1 else { throw PortfolioIOError.invalid("S Broker: ambiguous sale settlement reference.") }
    let note = references.first.map { "Abrechnungs-Nr. " + $0 }
    for index in result.transactions.indices { result.transactions[index].note = note }
    try appendImportTransaction(&result, refundContext, type: "TAX_REFUND", date: try importDate(refundRow[1]),
                                amount: amount, currency: refundRow[3], shares: sale.shares, securityID: sale.securityId, note: note)
    result.atomicBookingGroups = [result.transactions.map(\.id)]
    if separateAccount {
        result.warnings.append("S Broker: the sale account \(saleRow[2]) uses the primary destination. The tax refund account \(refundRow[2]) uses the selected counterpart. Verify both destinations before importing.")
    }
    return result
}
