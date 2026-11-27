import Foundation

/// A year-by-year view of Cockpit's property model, in the property's own
/// currency. Amounts and tax estimates come from the same months as the forecast.
package struct RealEstateAnnualCashFlow: Sendable {
  package enum TaxAttribution: String, Hashable, Sendable {
    case paymentYear, taxYear
  }

  package struct Year: Identifiable, Sendable {
    package let plan: RealEstatePlanYear
    private let cumulativePaymentYear: Decimal?
    private let cumulativeTaxYear: Decimal?
    private let recordedPaymentTax: Decimal?
    private let recordedAttributableTax: Decimal?
    package var id: String { plan.id }
    package var rent: Decimal? { hasUnavailableBookings ? nil : plan.rent }
    package var operatingCosts: Decimal? { hasUnavailableBookings ? nil : plan.operatingCosts }
    package var reserves: Decimal? { hasUnavailableBookings ? nil : plan.reserves }
    package var grossRent: Decimal? { plan.total(\.grossRent) }
    package var vacancyLoss: Decimal? { plan.total(\.vacancyLoss) }
    package var recoveries: Decimal? { plan.total(\.operatingCostRecoveries) }
    package var grossOperatingCosts: Decimal? { Self.adding(operatingCosts, recoveries) }
    package var beforeInterest: Decimal? {
      guard let rent, let operatingCosts, let reserves else { return nil }
      return rent - operatingCosts - reserves
    }
    package var beforePrincipalAndTax: Decimal? {
      guard let beforeInterest, let interest = plan.interest, let construction = plan.constructionInterest,
        let commitment = plan.commitmentInterest else { return nil }
      return beforeInterest - interest - construction - commitment
    }
    package var beforeTax: Decimal? { plan.cashFlow }
    package var taxBasisBeforeDepreciation: Decimal? { Self.adding(plan.taxableIncome, plan.depreciation) }
    package var hasUnavailableBookings: Bool { plan.months.contains(where: \.hasUnavailableBookings) }
    package var recordedMonths: Int { plan.months.filter(\.isRecorded).count }
    package var loanIDs: Set<UUID?> { Set(plan.months.flatMap { $0.loanCashFlow.keys }) }

    fileprivate init(plan: RealEstatePlanYear, cumulativePaymentYear: Decimal?, cumulativeTaxYear: Decimal?,
      recordedPaymentTax: Decimal?, recordedAttributableTax: Decimal?) {
      self.plan = plan
      self.cumulativePaymentYear = cumulativePaymentYear
      self.cumulativeTaxYear = cumulativeTaxYear
      self.recordedPaymentTax = recordedPaymentTax
      self.recordedAttributableTax = recordedAttributableTax
    }

    package func bookedTax(_ attribution: TaxAttribution) -> Decimal? {
      attribution == .paymentYear ? recordedPaymentTax : recordedAttributableTax
    }

    package func afterBookedTax(_ attribution: TaxAttribution) -> Decimal? {
      Self.adding(beforeTax, bookedTax(attribution))
    }

    package func taxEffect(_ attribution: TaxAttribution) -> Decimal? {
      attribution == .paymentYear ? plan.tax : plan.estimatedTaxForYear
    }

    package func afterTax(_ attribution: TaxAttribution) -> Decimal? {
      Self.adding(beforeTax, taxEffect(attribution))
    }

    package func cumulative(_ attribution: TaxAttribution) -> Decimal? {
      attribution == .paymentYear ? cumulativePaymentYear : cumulativeTaxYear
    }

    package func loanTotal(_ id: UUID?, _ key: KeyPath<RealEstateLoanCashFlow, Decimal?>) -> Decimal? {
      guard !hasUnavailableBookings else { return nil }
      var total: Decimal = 0
      for month in plan.months {
        guard let detail = month.loanCashFlow[id] else { continue }
        guard let value = detail[keyPath: key] else { return nil }
        total += value
      }
      return total
    }

    fileprivate static func adding(_ lhs: Decimal?, _ rhs: Decimal?) -> Decimal? {
      guard let lhs, let rhs else { return nil }
      return lhs + rhs
    }
  }

  package let years: [Year]
  package let payoffMonth: String?

  package init(property: RealEstateProperty, document: PortfolioDocument, at day: String,
    horizon: Int? = nil, recordedOnly: Bool = false
  ) {
    let planYears: [RealEstatePlanYear]
    let postedTax = property.confirmed(.taxPayment, through: day)
    let byPaymentYear = Dictionary(grouping: postedTax) { String($0.day.prefix(4)) }
    let byTaxYear = Dictionary(grouping: postedTax) { $0.values["taxYear"] ?? "" }
    func bookedTax(in entries: [RealEstateEntry]?) -> Decimal? {
      guard let entries else { return nil }
      var amount: Decimal = 0
      for entry in entries {
        guard let cash = entry.cashAmount, entry.hasCurrentLink(in: document, currency: property.currency) else { return nil }
        amount += cash
      }
      return amount
    }
    if recordedOnly {
      planYears = RealEstateProjection.recordedYears(property: property, document: document, through: day)
      payoffMonth = nil
    } else {
      let includesLoans = property.entries.contains { $0.kind == .loan }
      let standardHorizon = horizon ?? 34
      let projection = RealEstateProjection(property: property, document: document, at: day,
        horizon: includesLoans && horizon == nil ? RealEstateProjection.maximumProjectionYears : standardHorizon,
        includesActivityHistory: true)
      let modeledYears = projection.years
      let payoff = includesLoans ? Self.lastPayoff(in: projection.months, for: property, asOf: day) : nil
      payoffMonth = payoff
      if let payoff {
        // Keep the full payoff year so its annual cash flow and tax remain comparable.
        planYears = modeledYears.filter { $0.id <= String(payoff.prefix(4)) }
      } else if horizon == nil, includesLoans, let first = modeledYears.first, let firstYear = Int(first.id) {
        let reportYear = Int(day.prefix(4)) ?? firstYear
        planYears = Array(modeledYears.prefix(max(0, reportYear - firstYear) + standardHorizon))
      } else {
        planYears = modeledYears
      }
    }

    var paymentYearTotal: Decimal? = 0
    var taxYearTotal: Decimal? = 0
    years = planYears.map { year in
      paymentYearTotal = Year.adding(paymentYearTotal, year.cashAfterTax)
      taxYearTotal = Year.adding(taxYearTotal, Year.adding(year.cashFlow, year.estimatedTaxForYear))
      return Year(plan: year, cumulativePaymentYear: paymentYearTotal, cumulativeTaxYear: taxYearTotal,
        recordedPaymentTax: bookedTax(in: byPaymentYear[year.id]), recordedAttributableTax: bookedTax(in: byTaxYear[year.id]))
    }
  }

  private static func lastPayoff(in months: [RealEstatePlanMonth], for property: RealEstateProperty, asOf day: String) -> String? {
    guard let last = months.last, last.debt == 0,
      months.contains(where: { ($0.debt ?? 0) > 0 || ($0.principal ?? 0) > 0 }),
      let financingEnd = months.lastIndex(where: {
        $0.debt != 0 || ($0.drawdowns ?? 0) > 0 || ($0.principal ?? 0) > 0
      })
    else { return nil }
    // A zero before a later loan or draw is an undrawn balance, not the end of financing.
    let latestFinancing = property.entries.lazy.filter {
      [.loan, .draw, .refinance].contains($0.kind) && ($0.planned || $0.day <= day)
    }.map(\.day).max()
    guard let paid = months[financingEnd...].first(where: { $0.debt == 0 }),
      latestFinancing.map({ $0 <= paid.end }) ?? true
    else { return nil }
    return paid.end
  }
}
