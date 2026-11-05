import Foundation
import PortfolioCore

extension DashboardReportCache {
  func contributionReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: "fifo") else {
      return DashboardReportResult(
        report: .unavailable("Für diese Datenreihe sind Wertbeiträge noch nicht verfügbar."))
    }
    guard settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") else {
      return DashboardReportResult(
        report: .unavailable(
          "Das erweiterte Layout mit Lieferungen und Beiträgen je Währung ist noch nicht verfügbar."
        ))
    }
    let report = try calculateAttribution(document, options: options)
    let names = ledgerNames(document)
    var entries: [(name: String, value: Double)] = []
    for bucket in report.bySecurity {
      guard let securityId = bucket.securityId else { continue }
      let name = names[securityId] ?? securityId
      for (category, raw) in [
        ("Realisiert", bucket.realizedGain), ("Unrealisiert", bucket.unrealizedGain),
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

  mutating func dividendReport(
    _ widget: DashboardWidget, scope: DashboardScope, today: String
  ) throws -> DashboardReportResult {
    guard let date = WorkbenchFormat.day(today) else {
      return DashboardReportResult(report: .unavailable("Der Bewertungsstichtag ist ungültig."))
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
      let held = Set((status.overview?.holdings ?? []).map(\.securityId))
      securities = document.securities.filter { held.contains($0.id) }
    default:
      securities = document.securities
    }
    let filter = widget.configuration["DATE_TYPE_FILTER"] ?? "ALL_DATES"
    var events: [(date: String, security: Security, event: SecurityEvent, detail: String)] = []
    for security in securities {
      for event in security.events ?? [] where event.type == "DIVIDEND_PAYMENT" {
        let ex = filter != "PAYMENT_DATE" && event.date >= start ? event.date : nil
        let pay =
          filter != "EX_DIVIDEND_DATE" && (event.paymentDate ?? "") >= start
          ? event.paymentDate : nil
        if let ex, let pay, ex == pay {
          events.append((ex, security, event, "Ex- und Zahlungstag"))
        } else {
          if let ex { events.append((ex, security, event, "Ex-Tag")) }
          if let pay { events.append((pay, security, event, "Zahlungstag")) }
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

  func investmentHeatmap(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    let portfolioId: String?
    switch scope {
    case .client: portfolioId = nil
    case .portfolio(let id, _): portfolioId = id
    default:
      return DashboardReportResult(
        report: .unavailable("Für die Investitionen wird eine Portfoliodatenreihe benötigt."))
    }
    let gross = widget.configuration["NET_GROSS"] == "GROSS"
    let onlyPurchases = widget.configuration["EARNING_TYPE"] == "INVESTMENTS"
    let purchaseTypes: Set<String> = ["BUY", "DELIVERY_INBOUND"]
    let saleTypes: Set<String> = ["SELL", "DELIVERY_OUTBOUND"]
    var warnings: [String] = []
    var amounts = completeMonthTotals(interval)
    for row in document.transactions where row.ownerType == "portfolio" {
      let date = String(row.date.prefix(10))
      let purchase = purchaseTypes.contains(row.type)
      guard date > interval.start, date <= interval.end,
        portfolioId == nil || row.ownerId == portfolioId,
        purchase || (!onlyPurchases && saleTypes.contains(row.type)),
        let net = WorkbenchFormat.decimal(row.amount)
      else { continue }
      guard let deductions = gross ? transactionDeductions(row) : 0 else {
        warnings.append(
          "Gebühren oder Steuern der Buchung am \(date) sind nicht in der Buchungswährung bewertbar."
        )
        continue
      }
      let unsigned = gross ? net + (purchase ? -deductions : deductions) : net
      guard let amount = convertedMoney(unsigned, currency: row.currency, day: date) else {
        warnings.append("Ein Betrag in \(row.currency) am \(date) ist nicht bewertbar.")
        continue
      }
      amounts[String(date.prefix(7)), default: 0] += purchase ? amount : -amount
    }
    if !warnings.isEmpty {
      return DashboardReportResult(
        report: .unavailable("Die Investitionsübersicht ist unvollständig."),
        warnings: Array(Set(warnings)).sorted())
    }
    let rows = amounts.keys.sorted().map { month in
      DashboardPeriodPoint(
        label: month, date: month + "-01",
        value: NSDecimalNumber(decimal: amounts[month] ?? 0).doubleValue)
    }
    return DashboardReportResult(
      report: .heatmap(rows, style: .currency(document.baseCurrency)))
  }

  func earningsTaxonomyReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    let id = widget.configuration["TAXONOMY"] ?? document.taxonomies.first?.id
    guard let taxonomy = document.taxonomies.first(where: { $0.id == id }) else {
      return DashboardReportResult(report: .unavailable("Wähle eine Klassifizierung."))
    }
    guard let accounts = earningsAccounts(for: scope) else {
      return DashboardReportResult(
        report: .unavailable("Diese Datenreihe wird für Erträge noch nicht ausgewertet."))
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
      let debit = row.type == "INTEREST_CHARGE"
      guard let deductions = gross ? transactionDeductions(row) : 0 else {
        warnings.append(
          "Gebühren oder Steuern des Ertrags am \(date) sind nicht in der Buchungswährung bewertbar."
        )
        continue
      }
      let amount = gross ? net + (debit ? -deductions : deductions) : net
      guard let converted = convertedMoney(amount, currency: row.currency, day: date) else {
        warnings.append("Ein Ertrag in \(row.currency) am \(date) ist nicht bewertbar.")
        continue
      }
      balances[row.securityId ?? row.ownerId, default: 0] += debit ? -converted : converted
    }
    if !warnings.isEmpty {
      return DashboardReportResult(
        report: .unavailable("Die Ertragsklassifizierung ist unvollständig."),
        warnings: Array(Set(warnings)).sorted())
    }
    let negative = balances.filter { $0.value < 0 }
    warnings = negative.keys.sorted().map {
      "\(names[$0] ?? "Anlage"): Negative Erträge erscheinen nicht im Ringdiagramm."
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
              name: category.name + " · " + (names[vehicle] ?? "Anlage"),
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
          name: "Ohne Klassifizierung · " + (names[vehicle] ?? "Anlage"),
          value: NSDecimalNumber(decimal: rest.amount).doubleValue, color: 0x888e88))
    }
    return DashboardReportResult(
      report: .pie(slices, currency: document.baseCurrency), warnings: warnings)
  }

  func earningsAccounts(for scope: DashboardScope) -> Set<String>? {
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

private struct EarningsShare {
  let amount: Decimal
  let weight: Decimal
}

private func flattenedWeights(_ category: Classification) -> [String: Decimal] {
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

private func completeMonthTotals(_ interval: DashboardInterval) -> [String: Decimal] {
  let calendar = WorkbenchFormat.calendar
  guard let start = WorkbenchFormat.day(interval.start),
    let first = calendar.date(byAdding: .day, value: 1, to: start),
    let end = WorkbenchFormat.day(interval.end)
  else { return [:] }
  var cursor = calendar.dateInterval(of: .month, for: first)?.start ?? first
  var totals: [String: Decimal] = [:]
  for _ in 0..<1_200 {
    guard cursor <= end else { break }
    totals[String(WorkbenchFormat.iso(cursor).prefix(7))] = 0
    guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
    cursor = next
  }
  return totals
}

func dashboardCent(_ amount: Decimal) -> Decimal {
  let sign: Decimal = amount < 0 ? -1 : 1
  var minor = abs(amount) * 100
  var truncated = Decimal()
  NSDecimalRound(&truncated, &minor, 0, .down)
  if minor - truncated > 0.5 { truncated += 1 }
  return sign * truncated / 100
}

func transactionDeductions(_ row: Transaction) -> Decimal? {
  var result = Decimal.zero
  for unit in row.units where unit.type == "FEE" || unit.type == "TAX" {
    guard unit.currency == row.currency, let amount = WorkbenchFormat.decimal(unit.amount) else {
      return nil
    }
    result += amount
  }
  return result
}

func dashboardContributorCount(_ widget: DashboardWidget) -> Int {
  max(1, min(100, widget.configuration["COUNT"].flatMap(Int.init) ?? 3))
}

func earningTypes(_ widget: DashboardWidget) -> Set<String> {
  switch widget.configuration["EARNING_TYPE"] {
  case "DIVIDENDS": ["DIVIDENDS"]
  case "INTEREST": ["INTEREST", "INTEREST_CHARGE"]
  default: ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"]
  }
}

func settingValues(_ widget: DashboardWidget, _ key: String) -> Set<String> {
  Set(
    (widget.configuration[key] ?? "").split(separator: ",").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    })
}

func dashboardHex(_ raw: String?) -> UInt32? {
  guard let raw else { return nil }
  let value = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
  return value.count == 6 ? UInt32(value, radix: 16) : nil
}
