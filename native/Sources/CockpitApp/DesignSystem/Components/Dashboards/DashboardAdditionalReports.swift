import AppContracts
import AppInterface
import Foundation
import PortfolioCore

extension DashboardReportCache {
  package func contributionReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: "fifo") else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Value contributions are not yet available for this data series.")))
    }
    guard settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text(
            "The extended layout with deliveries and contributions by currency is not yet available."
          )
        ))
    }
    let report = try calculateAttribution(document, options: options)
    let names = ledgerNames(document)
    var entries: [(name: String, value: Double)] = []
    for bucket in report.bySecurity {
      guard let securityId = bucket.securityId, !hiddenSecurities.contains(securityId) else {
        continue
      }
      let name = names[securityId] ?? securityId
      for (category, raw) in [
        (L10n.text("Realised"), bucket.realizedGain),
        (L10n.text("Unrealised"), bucket.unrealizedGain),
      ] {
        guard let raw, let value = Double(raw), value != 0 else { continue }
        entries.append((name + " · " + category, value))
      }
    }
    let count = dashboardContributorCount(widget)
    let rows = entries.sorted { lhs, rhs in
      lhs.value == rhs.value ? lhs.name < rhs.name : lhs.value > rhs.value
    }.prefix(count).map { item in
      DashboardReportRow(
        title: item.name,
        value: DashboardNumber(value: item.value, style: .currency(report.currency)))
    }
    return DashboardReportResult(report: .rows(Array(rows)), warnings: report.warnings)
  }

  package mutating func dividendReport(
    _ widget: DashboardWidget, scope: DashboardScope, today: String
  ) throws -> DashboardReportResult {
    guard let date = WorkbenchFormat.day(today) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("The valuation date is invalid.")))
    }
    let calendar = WorkbenchFormat.calendar
    let first =
      switch widget.configuration["START_YEAR"] {
      case "ONE_WEEK_AGO": calendar.date(byAdding: .day, value: -7, to: date)
      case "ONE_MONTH_AGO": calendar.date(byAdding: .month, value: -1, to: date)
      case "THREE_MONTHS_AGO": calendar.date(byAdding: .month, value: -3, to: date)
      default: date
      }
    let start = first.map(WorkbenchFormat.iso) ?? today
    let securities: [Security]
    switch widget.configuration["SECURITY_FILTER"] {
    case "ACTIVE":
      securities = document.securities.filter { $0.retired != true }
    case "OWNED":
      let status = try snapshot(scope, interval: DashboardInterval(start: today, end: today))
      let holdings = status.overview?.holdings ?? []
      let held = Set(
        holdings.filter { $0.portfolioId.map(hiddenPortfolios.contains) != true }
          .map(\.securityId))
      securities = document.securities.filter { held.contains($0.id) }
    default:
      securities = document.securities
    }
    let filter = widget.configuration["DATE_TYPE_FILTER"] ?? "ALL_DATES"
    var events: [(date: String, security: Security, event: SecurityEvent, detail: String)] = []
    for security in securities where !hiddenSecurities.contains(security.id) {
      for event in security.events ?? [] where event.type == "DIVIDEND_PAYMENT" {
        let ex = filter != "PAYMENT_DATE" && event.date >= start ? event.date : nil
        let pay =
          filter != "EX_DIVIDEND_DATE" && (event.paymentDate ?? "") >= start
          ? event.paymentDate : nil
        if let ex, let pay, ex == pay {
          events.append((ex, security, event, L10n.text("Ex-date and payment date")))
        } else {
          if let ex {
            events.append((ex, security, event, L10n.text("Ex-date", key: "payment.exDate")))
          }
          if let pay { events.append((pay, security, event, L10n.text("Payment date"))) }
        }
      }
    }
    events.sort { lhs, rhs in
      if lhs.date != rhs.date { return lhs.date < rhs.date }
      return lhs.security.name.localizedStandardCompare(rhs.security.name) == .orderedAscending
    }
    let rows = events.map { value in
      DashboardReportRow(
        title: "\(WorkbenchFormat.dayLabel(value.date)) · \(value.security.name)",
        value: DashboardNumber(
          value: value.event.amount.flatMap(Double.init),
          style: .currency(value.event.currency ?? value.security.currency),
          detail: value.detail), securityId: value.security.id)
    }
    return DashboardReportResult(report: .rows(rows))
  }

  package func investmentHeatmap(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    let filtered: PortfolioDocument
    switch scope {
    case .client:
      filtered = document
    case .portfolio(let id, let includeAccount):
      filtered = try materializePortfolioReport(
        document, scope: .portfolio(id, includeReferenceAccount: includeAccount))
    default:
      return DashboardReportResult(
        report: .unavailable(L10n.text("Investments require a portfolio filter.")))
    }
    let mode = widget.configuration["EARNING_TYPE"] ?? "INVESTMENTS_MINUS_REVENUE"
    let value = widget.configuration["NET_GROSS"] ?? "NET"
    let layout = settingValues(widget, "LAYOUT")
    guard ["", "INVESTMENTS_MINUS_REVENUE", "INVESTMENTS"].contains(mode),
      ["", "NET", "GROSS"].contains(value), layout.isSubset(of: ["AVERAGE"])
    else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("The imported investment configuration is not yet supported.")))
    }
    let average = layout.contains("AVERAGE")
    let rows = try calculateInvestmentHeatmap(
      filtered, start: interval.start, end: interval.end, purchasesOnly: mode == "INVESTMENTS",
      gross: value == "GROSS", average: average)
    return DashboardReportResult(
      report: .investmentHeatmap(rows, currency: document.baseCurrency, showAverage: average))
  }

  package func earningsTaxonomyReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    let id = widget.configuration["TAXONOMY"] ?? document.taxonomies.first?.id
    guard let taxonomy = document.taxonomies.first(where: { $0.id == id }) else {
      return DashboardReportResult(report: .unavailable(L10n.text("Select a classification.")))
    }
    guard let accounts = earningsAccounts(for: scope) else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Income reporting for this data series is not yet supported."))
      )
    }
    let earnings = earningTypes(widget)
    let gross = widget.configuration["NET_GROSS"] == "GROSS"
    let names = ledgerNames(document)
    var balances: [String: Decimal] = [:]
    var warnings: [String] = []
    for row in document.transactions
    where row.ownerType == "account" && accounts.contains(row.ownerId) {
      let date = String(row.date.prefix(10))
      guard date > interval.start, date <= interval.end, earnings.contains(row.type),
        let net = WorkbenchFormat.decimal(row.amount)
      else { continue }
      let id = row.securityId ?? row.ownerId
      guard !hiddenSecurities.contains(id) else { continue }
      let debit = row.type == "INTEREST_CHARGE"
      guard let deductions = gross ? transactionDeductions(row) : 0 else {
        warnings.append(
          L10n.text(
            "Fees or taxes on income received on %@ could not be valued in the transaction currency.",
            date)
        )
        continue
      }
      let amount = gross ? net + (debit ? -deductions : deductions) : net
      guard let converted = convertedMoney(amount, currency: row.currency, day: date) else {
        warnings.append(
          L10n.text("An income payment in %@ on %@ could not be valued.", row.currency, date))
        continue
      }
      balances[id, default: 0] += debit ? -converted : converted
    }
    if !warnings.isEmpty {
      return DashboardReportResult(
        report: .unavailable(L10n.text("The income classification is incomplete.")),
        warnings: Array(Set(warnings)).sorted())
    }
    let negative = balances.filter { $0.value < 0 }
    warnings = negative.keys.sorted().map {
      L10n.text(
        "%@: Negative income does not appear in the donut chart.", names[$0] ?? L10n.text("Asset"))
    }
    var remaining = balances.filter { $0.value > 0 }.mapValues {
      EarningsShare(amount: $0, weight: 10_000)
    }
    var slices: [DashboardSlice] = []
    for category in taxonomy.root.children {
      let assignments = flattenedWeights(category)
      var categorySlices: [DashboardSlice] = []
      for (vehicle, weight) in assignments.sorted(by: { $0.key < $1.key }) {
        guard let previous = remaining[vehicle], previous.amount > 0, previous.weight > 0,
          weight > 0
        else { continue }
        let usedWeight = min(weight, previous.weight)
        let value =
          usedWeight == previous.weight
          ? previous.amount
          : dashboardCent(previous.amount * usedWeight / previous.weight)
        remaining[vehicle] = EarningsShare(
          amount: previous.amount - value, weight: previous.weight - usedWeight)
        if value > 0 {
          categorySlices.append(
            DashboardSlice(
              id: category.id + "/" + vehicle,
              name: category.name + " · " + (names[vehicle] ?? L10n.text("Asset")),
              value: NSDecimalNumber(decimal: value).doubleValue,
              color: dashboardHex(category.color)))
        }
      }
      slices += categorySlices.sorted { $0.value > $1.value }
    }
    let uncategorized = remaining.sorted { $0.value.amount > $1.value.amount }
    for (vehicle, rest) in uncategorized where rest.amount > 0 {
      slices.append(
        DashboardSlice(
          id: "unassigned/" + vehicle,
          name: L10n.text("Unclassified · ") + (names[vehicle] ?? L10n.text("Asset")),
          value: NSDecimalNumber(decimal: rest.amount).doubleValue, color: 0x888e88))
    }
    return DashboardReportResult(
      report: .pie(slices, currency: document.baseCurrency), warnings: warnings)
  }

  package func earningsAccounts(for scope: DashboardScope) -> Set<String>? {
    switch scope {
    case .client: Set(document.accounts.map(\.id))
    case .account(let id): [id]
    case .portfolio(let id, let includeAccount):
      includeAccount
        ? Set(
          document.portfolios.first(where: { $0.id == id })?.referenceAccountId.map { [$0] } ?? [])
        : []
    default: nil
    }
  }
}

package struct EarningsShare {
  package let amount: Decimal
  package let weight: Decimal

  package init(amount: Decimal, weight: Decimal) {
    self.amount = amount
    self.weight = weight
  }
}

package func flattenedWeights(_ category: Classification) -> [String:
  Decimal]
{
  var values: [String: Decimal] = [:]
  var nodes = [category]
  while let node = nodes.popLast() {
    for item in node.assignments {
      values[item.vehicleId, default: 0] += WorkbenchFormat.decimal(item.weight) ?? 0
    }
    nodes.append(contentsOf: node.children)
  }
  return values
}

package func dashboardCent(_ amount: Decimal) -> Decimal {
  let sign: Decimal = amount < 0 ? -1 : 1
  var minor = abs(amount) * 100
  var truncated = Decimal()
  NSDecimalRound(&truncated, &minor, 0, .down)
  if minor - truncated > 0.5 { truncated += 1 }
  return sign * truncated / 100
}

package func transactionDeductions(_ row: Transaction) -> Decimal? {
  var result = Decimal.zero
  for unit in row.units where unit.type == "FEE" || unit.type == "TAX" {
    guard unit.currency == row.currency, let amount = WorkbenchFormat.decimal(unit.amount) else {
      return nil
    }
    result += amount
  }
  return result
}

package func dashboardContributorCount(_ widget: DashboardWidget) -> Int {
  max(1, min(100, widget.configuration["COUNT"].flatMap(Int.init) ?? 3))
}

package func earningTypes(_ widget: DashboardWidget) -> Set<String> {
  switch widget.configuration["EARNING_TYPE"] {
  case "DIVIDENDS": ["DIVIDENDS"]
  case "INTEREST": ["INTEREST", "INTEREST_CHARGE"]
  default: ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"]
  }
}

package func settingValues(_ widget: DashboardWidget, _ key: String) -> Set<String> {
  Set(
    (widget.configuration[key] ?? "").split(separator: ",").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    })
}

package func dashboardHex(_ raw: String?) -> UInt32? {
  guard let raw else { return nil }
  let value = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
  return value.count == 6 ? UInt32(value, radix: 16) : nil
}
