import Foundation
import PortfolioCore

/// Reads version 3 undo and redo entries during the SQLite migration.
struct HistoryDelta: Decodable {
  static let magic = Data("VPPD1".utf8)

  private struct SecurityChange: Decodable {
    let index: Int
    let id: String
    let prices: Insertions<Price>
    let latest: Price?
    let latestDetails: LatestQuoteDetails?
  }

  private let securityList: Insertions<Security>?
  private let securityChanges: [SecurityChange]
  private let transactions: Insertions<Transaction>
  private let exchangeRates: Insertions<ExchangeRate>
  private let hasExchangeRates: Bool

  func applying(to document: PortfolioDocument) throws -> PortfolioDocument {
    var result = document
    if let securityList { result.securities = try securityList.applying(to: result.securities) }
    for change in securityChanges {
      guard result.securities.indices.contains(change.index),
        result.securities[change.index].id == change.id
      else { throw StoreError.invalidData }
      var security = result.securities[change.index]
      security.prices = try change.prices.applying(to: security.prices)
      security.latest = change.latest
      security.latestDetails = change.latestDetails
      result.securities[change.index] = security
    }
    result.transactions = try transactions.applying(to: result.transactions)
    let rates = try exchangeRates.applying(to: result.exchangeRates ?? [])
    guard hasExchangeRates || rates.isEmpty else { throw StoreError.invalidData }
    result.exchangeRates = hasExchangeRates ? rates : nil
    return result
  }
}

private struct Insertions<Element: Decodable>: Decodable {
  private struct Insertion: Decodable {
    let index: Int
    let value: Element
  }

  private let sourceCount: Int
  private let removed: [Int]
  private let added: [Insertion]

  func applying(to source: [Element]) throws -> [Element] {
    guard source.count == sourceCount, removed.count <= source.count,
      removed.isEmpty || added.isEmpty else { throw StoreError.invalidData }
    if removed.isEmpty && added.isEmpty { return source }
    let count = source.count - removed.count + added.count
    var result: [Element] = []
    result.reserveCapacity(count)
    var cursor = 0
    var removedCursor = 0
    var addedCursor = 0
    for index in 0..<count {
      if addedCursor < added.count, added[addedCursor].index == index {
        result.append(added[addedCursor].value)
        addedCursor += 1
      } else {
        while removedCursor < removed.count, removed[removedCursor] == cursor {
          removedCursor += 1
          cursor += 1
        }
        guard cursor < source.count else { throw StoreError.invalidData }
        result.append(source[cursor])
        cursor += 1
      }
    }
    while removedCursor < removed.count, removed[removedCursor] == cursor {
      removedCursor += 1
      cursor += 1
    }
    guard cursor == source.count, removedCursor == removed.count, addedCursor == added.count
    else { throw StoreError.invalidData }
    return result
  }
}
