import ImportKit
import Foundation
import PortfolioCore

private struct PositionPurchaseKey: Hashable {
  let date: String
  let securityId: String
  let currency: String
  let amount: Decimal
  let shares: Decimal

  init?(_ purchase: Transaction) {
    guard let securityId = purchase.securityId else { return nil }
    let amount = decimalValue(purchase.amount), shares = decimalValue(purchase.shares)
    guard !amount.isNaN, !shares.isNaN else { return nil }
    switch purchase.date.count {
    case 10: date = purchase.date + "T00:00:00"
    case 16: date = purchase.date + ":00"
    default: date = purchase.date
    }
    self.securityId = securityId
    self.currency = purchase.currency
    self.amount = amount
    self.shares = shares
  }
}

func positionCSVDuplicatePurchaseIds(
  _ transactions: [Transaction], in document: PortfolioDocument, account: Account, portfolio: Portfolio
) -> Set<String> {
  func note(_ purchase: Transaction) -> String? {
    let text = purchase.note?.trimmingCharacters(in: .whitespacesAndNewlines)
    return text?.isEmpty == false ? text : nil
  }

  let candidates = transactions.filter { $0.ownerType == "portfolio" }
  let pairs = Dictionary(grouping: document.transactions, by: \.crossEntryId)
  var existing: [PositionPurchaseKey: [String?: Int]] = [:]
  for purchase in document.transactions
  where purchase.type == "BUY" && purchase.ownerType == "portfolio" && purchase.ownerId == portfolio.id {
    guard let pair = purchase.crossEntryId, let sides = pairs[pair], sides.count == 2,
      let debit = sides.first(where: { $0.ownerType == "account" }),
      debit.ownerId == account.id, debit.type == "BUY", debit.currency == purchase.currency,
      debit.securityId == purchase.securityId, let key = PositionPurchaseKey(purchase),
      decimalValue(debit.amount) == key.amount
    else { continue }
    existing[key, default: [:]][note(purchase), default: 0] += 1
  }

  // A stored pair can account for only one row. Match equal notes first so a
  // row without a note cannot consume the sole candidate of a later named row.
  var duplicateIds = Set<String>()
  for purchase in candidates {
    guard let key = PositionPurchaseKey(purchase), let count = existing[key]?[note(purchase)],
      count > 0 else { continue }
    existing[key]?[note(purchase)] = count - 1
    duplicateIds.insert(purchase.id)
  }
  for purchase in candidates where !duplicateIds.contains(purchase.id) && note(purchase) != nil {
    guard let key = PositionPurchaseKey(purchase), let count = existing[key]?[nil], count > 0
    else { continue }
    existing[key]?[nil] = count - 1
    duplicateIds.insert(purchase.id)
  }
  let unmatched = existing.mapValues { $0.values.reduce(0, +) }
  var missingNoteMatches: [PositionPurchaseKey: Int] = [:]
  for purchase in candidates where !duplicateIds.contains(purchase.id) && note(purchase) == nil {
    guard let key = PositionPurchaseKey(purchase),
      missingNoteMatches[key, default: 0] < unmatched[key, default: 0] else { continue }
    missingNoteMatches[key, default: 0] += 1
    duplicateIds.insert(purchase.id)
  }
  var seen: [PositionPurchaseKey: Set<String?>] = [:]
  for purchase in candidates {
    guard let key = PositionPurchaseKey(purchase) else { continue }
    if !seen[key, default: []].insert(note(purchase)).inserted {
      duplicateIds.insert(purchase.id)
    }
  }
  return duplicateIds
}
