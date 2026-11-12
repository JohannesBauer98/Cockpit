import PortfolioCore
import ImportKit
import PDFAdapters

public func applyTradeRepublicDividendCorrection(
    _ preview: TradeRepublicDividendCorrectionPreview, to document: PortfolioDocument
) throws -> PortfolioDocument {
    let current = try trMatchCorrection(preview.evidence, in: document, accountId: preview.original.ownerId)
    guard current.original == preview.original,
          current.replacement == preview.replacement,
          let index = document.transactions.firstIndex(where: { $0.id == preview.original.id })
    else { throw trError("Die ursprüngliche Buchung wurde seit der Vorschau geändert.") }
    var result = document
    if let replacement = current.replacement {
        result.transactions[index] = replacement
    } else {
        result.transactions.remove(at: index)
    }
    try validatePortfolioXMLMutation(result)
    return result
}

