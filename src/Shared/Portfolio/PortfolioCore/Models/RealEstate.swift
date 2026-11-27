import Foundation

public enum RealEstateStatus: String, Codable, Sendable, CaseIterable {
  case planning, owned, sold, archived
}

public enum RealEstateKind: String, Codable, Sendable, CaseIterable {
  case unit, contact, acquisition, purchasePayment, sale, lease, rentChange, vacancy, deposit, rent, expense
  case refund, settlement, reserve, recurring, maintenance, loan, balance, draw, payment
  case payoff, refinance, milestone, constructionInterest, valuation, rentPlan, annualPlan
  case capital, tax, taxPayment, scenario, document

  public var isCashFlow: Bool {
    switch self {
    case .rent, .expense, .refund, .settlement, .draw, .payment, .payoff, .constructionInterest, .taxPayment, .purchasePayment:
      true
    default: false
    }
  }

  public var isDebtMovement: Bool {
    switch self {
    case .draw, .payment, .payoff: true
    default: false
    }
  }

  public var isOperatingCashFlow: Bool { isCashFlow && self != .draw && self != .taxPayment && self != .purchasePayment }
}

public struct RealEstateEntry: Codable, Sendable, Equatable, Identifiable {
  public var id: UUID
  public var kind: RealEstateKind
  public var name: String
  /// ISO calendar day, without a time or a time zone.
  public var day: String
  public var planned: Bool
  public var values: [String: String]
  public var relatedID: UUID?
  public var transactionID: String?

  public init(id: UUID = UUID(), kind: RealEstateKind, name: String, day: String,
    planned: Bool = false, values: [String: String] = [:], relatedID: UUID? = nil,
    transactionID: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.name = name
    self.day = day
    self.planned = planned
    self.values = values
    self.relatedID = relatedID
    self.transactionID = transactionID
  }

  public func number(_ key: String) -> Decimal? {
    try? decimal(values[key] ?? "")
  }

  public var cashAmount: Decimal? {
    guard kind.isCashFlow else { return nil }
    if (kind == .taxPayment || kind == .purchasePayment), number("amount") == nil { return nil }
    let amount = number("amount") ?? 0
    switch kind {
    case .rent: return amount + (number("parking") ?? 0) + (number("utilities") ?? 0)
    case .payment, .payoff: return -(amount + (number("interest") ?? 0) + (number("fees") ?? 0))
    case .expense, .constructionInterest, .purchasePayment: return -amount
    case .taxPayment: return values["direction"] == "refund" ? amount : -amount
    case .settlement: return values["direction"] == "refund" ? -amount : amount
    default: return amount
    }
  }

  public var reserveCashAmount: Decimal? {
    guard kind == .reserve, let amount = number("amount") else { return nil }
    return values["direction"] == "refund" ? amount : -amount
  }

  public func hasCurrentLink(in document: PortfolioDocument, currency: String) -> Bool {
    hasCurrentLink(currency: currency) { id in document.transactions.first { $0.id == id } }
  }

  func hasCurrentLink(currency: String, transaction: (String) -> Transaction?) -> Bool {
    guard let transactionID else { return true }
    guard let tx = transaction(transactionID),
      let cashAmount, tx.ownerType == "account", tx.currency == currency,
      tx.date.prefix(10) == day, let amount = try? decimal(tx.amount)
    else { return false }
    let inflows = ["DEPOSIT", "INTEREST", "DIVIDENDS", "FEES_REFUND", "TAX_REFUND", "SELL", "TRANSFER_IN"]
    let outflows = ["REMOVAL", "INTEREST_CHARGE", "FEES", "TAXES", "BUY", "TRANSFER_OUT"]
    return (inflows.contains(tx.type) && cashAmount == amount)
      || (outflows.contains(tx.type) && cashAmount == -amount)
  }
}

public struct RealEstateSourceRow: Codable, Sendable, Equatable, Identifiable {
  public var id: Int
  public var cells: [String: String]
  public init(id: Int, cells: [String: String]) {
    self.id = id
    self.cells = cells
  }
}

public struct RealEstateSourceSheet: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var rows: [RealEstateSourceRow]
  public init(id: String, rows: [RealEstateSourceRow]) {
    self.id = id
    self.rows = rows
  }
}

/// Saved by earlier versions. Kept so existing portfolios round-trip without data loss.
public struct RealEstatePlanningBaseline: Codable, Equatable, Sendable {
  public let approvedOn: String
  public let months: [String: [String: String]]
}

public struct RealEstateProperty: Codable, Sendable, Equatable, Identifiable {
  public var id: UUID
  public var name: String
  public var address: String
  public var category: String
  public var currency: String
  public var sharePercent: String
  public var status: RealEstateStatus
  public var debtFree: Bool
  public var note: String
  public var entries: [RealEstateEntry]
  public var constructionCompletionDay: String?
  public var handoverDay: String?
  public var archivedOn: String?
  public var sourceName: String?
  public var sourceSheets: [RealEstateSourceSheet]?
  public var planningBaseline: RealEstatePlanningBaseline?
  public var planningHistory: [RealEstatePlanningBaseline]?
  public var planningClosedThrough: String?

  public init(id: UUID = UUID(), name: String, address: String = "", category: String = "",
    currency: String = "EUR", sharePercent: String = "100", status: RealEstateStatus = .owned,
    debtFree: Bool = false, note: String = "", entries: [RealEstateEntry] = [],
    constructionCompletionDay: String? = nil
  ) {
    self.id = id
    self.name = name
    self.address = address
    self.category = category
    self.currency = currency
    self.sharePercent = sharePercent
    self.status = status
    self.debtFree = debtFree
    self.note = note
    self.entries = entries
    self.constructionCompletionDay = constructionCompletionDay
  }

  public var fraction: Decimal { ((try? decimal(sharePercent)) ?? 0) / 100 }

  public func value(at day: String) -> Decimal? {
    confirmed(.valuation, through: day).last?.number("amount").map { $0 * fraction }
  }

  public func belongsToHoldings(at day: String) -> Bool {
    switch status {
    case .planning: return false
    case .owned, .sold, .archived:
      if status == .archived, archivedOn.map({ day < $0 }) != true { return false }
      if let handoverDay, day < handoverDay { return false }
      if let purchase = entries.filter({ $0.kind == .acquisition && !$0.planned }).map(\.day).min(),
        purchase > day { return false }
      if let sale = entries.filter({ $0.kind == .sale && !$0.planned }).map(\.day).min() {
        return day < sale
      }
      return status == .owned || status == .archived
    }
  }

  public func isBeforeHandover(at day: String) -> Bool {
    if status == .planning { return true }
    if status == .archived, archivedOn.map({ day < $0 }) != true { return false }
    return handoverDay.map { day < $0 } ?? false
  }

  public func confirmed(_ kind: RealEstateKind, through day: String) -> [RealEstateEntry] {
    entries.filter { $0.kind == kind && !$0.planned && $0.day <= day }.sorted {
      ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString)
    }
  }

  public func balance(for loan: RealEstateEntry, at day: String, in document: PortfolioDocument? = nil) -> Decimal? {
    loanBalance(for: loan, through: day, in: document)
  }

  public func debt(at day: String) -> Decimal? {
    debtFromLoans(at: day, in: nil)
  }

  func debtFromLoans(at day: String, in document: PortfolioDocument?) -> Decimal? {
    let loans = entries.filter { $0.kind == .loan && $0.day <= day &&
      (!$0.planned || hasConfirmedPrincipal(for: $0, through: day)) }
    if loans.isEmpty { return debtFree ? 0 : nil }
    let balances = loans.compactMap { balance(for: $0, at: day, in: document) }
    return balances.count == loans.count ? balances.reduce(0, +) * fraction : nil
  }

  public func cashFlow(from: String, through day: String, in document: PortfolioDocument) -> Decimal? {
    let relevant = entries.filter { !$0.planned && $0.kind.isOperatingCashFlow && $0.day >= from && $0.day <= day }
    guard relevant.allSatisfy({ $0.hasCurrentLink(in: document, currency: currency) }) else { return nil }
    return relevant.compactMap(\.cashAmount).reduce(0, +) * fraction
  }
}

