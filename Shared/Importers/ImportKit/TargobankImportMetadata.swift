import Foundation
import PortfolioCore

package struct TargobankPrimary: Codable, Sendable {
  package let transactionID: String
  package let isin: String
  package let wkn: String
  package init(transactionID: String, isin: String, wkn: String) {
    self.transactionID = transactionID
    self.isin = isin
    self.wkn = wkn
  }

}

package struct TargobankTaxAttachment: Codable, Sendable {
  package let id: String
  package let transactionID: String?
  package let primaryType: String
  package let isin: String
  package let wkn: String
  package let date: String
  package let shares: String
  package let currency: String
  package let accountID: String
  package let amount: String
  package let gross: String
  package let note: String

  package func identifiesSkipped(_ item: ImportSkippedItem) -> Bool {
    item.reason == "Steuerbeilage ohne Zahlbetrag" && item.isin == isin
      && item.date == date && item.amount == amount && item.shares == shares && item.currency == currency
  }
  package init(id: String, transactionID: String?, primaryType: String, isin: String, wkn: String, date: String, shares: String, currency: String, accountID: String, amount: String, gross: String, note: String) {
    self.id = id
    self.transactionID = transactionID
    self.primaryType = primaryType
    self.isin = isin
    self.wkn = wkn
    self.date = date
    self.shares = shares
    self.currency = currency
    self.accountID = accountID
    self.amount = amount
    self.gross = gross
    self.note = note
  }

}

public struct TargobankImportMetadata: Codable, Sendable {
  package var primaries: [TargobankPrimary]
  package var attachments: [TargobankTaxAttachment]
  public var primaryTransactionIDs: [String] { primaries.map(\.transactionID) }
  package init(primaries: [TargobankPrimary], attachments: [TargobankTaxAttachment]) {
    self.primaries = primaries
    self.attachments = attachments
  }

}

