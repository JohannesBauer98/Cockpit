import ImportKit
import PortfolioCore

public func applyDeliveryReversal(
  _ preview: DeliveryReversalPreview, to document: PortfolioDocument
) throws -> PortfolioDocument {
  let current = try previewDeliveryReversal(document, transactionId: preview.before.id)
  guard current == preview, let index = document.transactions.firstIndex(of: preview.before) else {
    throw PortfolioIOError.invalid("Die Lieferung wurde seit der Vorschau geändert.")
  }
  var updated = document
  updated.transactions[index] = preview.after
  try validatePortfolioXMLMutation(updated)
  return updated
}
