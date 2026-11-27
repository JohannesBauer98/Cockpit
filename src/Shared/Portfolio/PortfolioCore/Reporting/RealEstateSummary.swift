import Foundation

public struct RealEstateSummary: Sendable {
  public let value: Decimal?
  public let debt: Decimal?
  public let cashFlow: Decimal?
  public let constructionDebt: Decimal?

  public var equity: Decimal? { value.flatMap { value in debt.map { value - $0 } } }

  public init(document: PortfolioDocument, at day: String, from: String) {
    self.init(document: document, at: day, from: from, fx: try? PortfolioFX(document))
  }

  init(document: PortfolioDocument, at day: String, from: String?, fx: PortfolioFX?) {
    let properties = (document.realEstate ?? []).filter { $0.belongsToHoldings(at: day) }
    func total(_ scope: [RealEstateProperty] = properties, _ select: (RealEstateProperty) -> Decimal?) -> Decimal? {
      var sum: Decimal = 0
      for property in scope {
        guard let amount = select(property) else { return nil }
        if amount == 0 { continue }
        if property.currency == document.baseCurrency { sum += amount }
        else {
          guard let raw = try? fx?.convert(decimalString(amount), from: property.currency,
            to: document.baseCurrency, date: day), let converted = try? decimal(raw)
          else { return nil }
          sum += converted
        }
      }
      return sum
    }
    value = total { $0.value(at: day) }
    debt = total { property in property.debt(at: day, in: document) }
    cashFlow = from.flatMap { start in total { $0.cashFlow(from: start, through: day, in: document) } }
    constructionDebt = total((document.realEstate ?? []).filter { $0.isBeforeHandover(at: day) }) { property in
      property.constructionLoanDebt(at: day, in: document)
    }
  }
}

extension RealEstateProperty {
  package func constructionLoanDebt(at day: String, in document: PortfolioDocument) -> Decimal? {
    let loans = entries.filter { $0.kind == .loan && $0.day <= day && hasConfirmedPrincipal(for: $0, through: day) }
    var total: Decimal = 0
    for loan in loans {
      guard let balance = observedLoanBalance(for: loan, through: day, in: document) else { return nil }
      total += balance
    }
    return total * fraction
  }

  public func debt(at day: String, in document: PortfolioDocument) -> Decimal? {
    let movements = entries.filter { !$0.planned && $0.kind.isDebtMovement && $0.day <= day }
    guard movements.allSatisfy({ entry in
      // A subsequently confirmed statement supersedes a broken link.
      if let loanID = entry.relatedID,
        confirmed(.balance, through: day).contains(where: { $0.relatedID == loanID && $0.day >= entry.day }) {
        return true
      }
      return entry.hasCurrentLink(in: document, currency: currency)
    }) else { return nil }
    return debtFromLoans(at: day, in: document)
  }

  /// Annualized contractual cold rent divided by the latest full market value.
  public func grossRentalYield(at day: String) -> Decimal? {
    guard let marketValue = value(at: day), marketValue > 0, belongsToHoldings(at: day) else { return nil }
    let leases = confirmed(.lease, through: day).filter { $0.values["until"].map { $0 >= day } ?? true }
    guard !leases.isEmpty else { return nil }
    let adjustments = confirmed(.rentChange, through: day)
    let rent = leases.reduce(Decimal(0)) { total, lease in
      let terms = adjustments.last { $0.relatedID == lease.id } ?? lease
      return total + (terms.number("amount") ?? 0) + (terms.number("parking") ?? 0)
    }
    return rent * 12 * fraction / marketValue * 100
  }
}

