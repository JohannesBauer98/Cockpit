import AppContracts
import Foundation
import PortfolioCore

extension DashboardReportCache {
  func topReturnReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Security returns are not calculated for this selection.")))
    }
    let records = try calculateSecurityPerformance(document, options: options)
    let count = dashboardContributorCount(widget)
    let visible = records.filter { !hiddenSecurities.contains($0.securityId) }
    let rows = visible.filter { $0.twr != nil }
      .sorted { ($0.twr ?? 0) > ($1.twr ?? 0) }.prefix(count)
    return DashboardReportResult(
      report: .rows(
        rows.map { item in
          DashboardReportRow(
            title: item.name, value: DashboardNumber(value: item.twr, style: .percentage))
        }), warnings: visible.flatMap { $0.warnings })
  }

  func fireReport(
    _ widget: DashboardWidget, series: DashboardScopeSnapshot, interval: DashboardInterval
  ) -> DashboardReportResult {
    let endValue =
      series.overview?.totalValue.flatMap(Double.init)
      ?? series.security?.endValue.flatMap(Double.init)
    let target = widget.configuration["FIRE_NUMBER"].flatMap(Double.init).map { $0 / 100 }
    let savings = widget.configuration["FIRE_MONTHLY_SAVINGS"].flatMap(Double.init).map { $0 / 100 }
    let returns = widget.configuration["FIRE_RETURNS"].flatMap(Double.init)
    let years = endValue.flatMap { value in
      target.flatMap { target in
        savings.flatMap { savings in
          returns.map {
            fireYears(current: value, target: target, savings: savings, annualReturn: $0)
          }
        }
      }
    }
    let date: String? = years.flatMap { years in
      guard years > 0, years < 50 - 0.01 / 12,
        let base = WorkbenchFormat.day(interval.end),
        let goal = WorkbenchFormat.calendar.date(
          byAdding: .day, value: Int((years * 365.25).rounded()), to: base)
      else { return nil }
      return WorkbenchFormat.dayLabel(WorkbenchFormat.iso(goal))
    }
    let detail =
      date
      ?? (years.map { $0 >= 50 ? L10n.text("Target date beyond the 50-year horizon") : nil }
        ?? nil)
    return DashboardReportResult(
      report: .rows([
        DashboardReportRow(
          title: L10n.text("Current Assets"),
          value: DashboardNumber(value: endValue, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Target Assets"),
          value: DashboardNumber(value: target, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Monthly Savings"),
          value: DashboardNumber(value: savings, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Assumed Annual Return"),
          value: DashboardNumber(value: returns.map { $0 * 100 }, style: .percentage)),
        DashboardReportRow(
          title: L10n.text("Estimated Time to Target"),
          value: DashboardNumber(value: years, style: .years, detail: detail)),
      ]), warnings: series.warnings)
  }

  mutating func ratioReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let other = resolvedSeries(widget.configuration["SECONDARY_DATA_SERIES"]) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("The comparison data series is not yet supported.")))
    }
    let end = DashboardInterval(start: interval.end, end: interval.end)
    let numerator = try snapshot(scope, interval: end)
    let denominator = try snapshot(other, interval: end)
    let lhs =
      numerator.overview?.totalValue.flatMap(Double.init)
      ?? numerator.security?.endValue.flatMap(Double.init)
    let rhs =
      denominator.overview?.totalValue.flatMap(Double.init)
      ?? denominator.security?.endValue.flatMap(Double.init)
    let result = lhs.flatMap { value in rhs.flatMap { $0 != 0 ? value / $0 * 100 : nil } }
    return DashboardReportResult(
      report: .number(DashboardNumber(value: result, style: .percentage)),
      warnings: numerator.warnings + denominator.warnings)
  }

  func exchangeRateReport(_ widget: DashboardWidget, interval: DashboardInterval) throws
    -> DashboardReportResult
  {
    let pair = widget.configuration["EXCHANGE_RATE_SERIES"] ?? "EUR/USD"
    let parts = pair.split(separator: "/").map(String.init)
    guard parts.count == 2, parts.allSatisfy({ $0.count == 3 }) else {
      throw ViewInputError(L10n.text("The currency pair is invalid."))
    }
    let raw = try exchangeRate(document, from: parts[0], to: parts[1], date: interval.end)
    let warnings =
      raw == nil
      ? [L10n.text("No exchange rate is available for %@ on the valuation date.", pair)] : []
    return DashboardReportResult(
      report: .number(DashboardNumber(value: raw.flatMap(Double.init), style: .rate, detail: pair)),
      warnings: warnings)
  }

  package func scopeName(_ scope: DashboardScope) -> String {
    switch scope {
    case .client: "Portfolio"
    case .portfolio(let id, let include):
      (document.portfolios.first { $0.id == id }?.name ?? L10n.text("Portfolio"))
        + (include ? L10n.text(" + Account") : "")
    case .account(let id): document.accounts.first { $0.id == id }?.name ?? L10n.text("Account")
    case .security(let id), .benchmark(let id):
      document.securities.first { $0.id == id }?.name ?? L10n.text("Security")
    }
  }

  func activityReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Trading activity is not yet calculated for this selection.")))
    }
    let aggregation = widget.configuration["AGGREGATION"] ?? "COUNT"
    let yearly = aggregation.hasSuffix("_BY_YEAR")
    let asSum = aggregation.hasPrefix("SUM")
    let types: [String] =
      switch widget.configuration["TRANSACTION_FILTER"] {
      case "BUYS_ONLY": ["BUY"]
      case "SELLS_ONLY": ["SELL"]
      case "ALL_INBOUND": ["BUY", "DELIVERY_INBOUND"]
      case "ALL_OUTBOUND": ["SELL", "DELIVERY_OUTBOUND"]
      default: ["BUY", "DELIVERY_INBOUND", "SELL", "DELIVERY_OUTBOUND"]
      }
    var warnings: [String] = []
    let chartSeries = types.enumerated().map { position, type in
      let rows = document.transactions.filter { row in
        row.ownerType == "portfolio" && row.type == type
          && (options.portfolioId == nil || row.ownerId == options.portfolioId)
          && String(row.date.prefix(10)) > interval.start
          && String(row.date.prefix(10)) <= interval.end
      }
      let values = rows.compactMap { row -> (String, Double)? in
        let day = String(row.date.prefix(10))
        if !asSum { return (day, 1) }
        guard let amount = WorkbenchFormat.decimal(row.amount),
          let converted = convertedMoney(amount, currency: row.currency, day: day)
        else {
          warnings.append(
            L10n.text(
              "The %@/%@ exchange rate on %@ is missing.", row.currency, document.baseCurrency, day)
          )
          return nil
        }
        return (day, NSDecimalNumber(decimal: converted).doubleValue)
      }
      let periods = sumPeriods(values, period: yearly ? .year : .month)
      let points = periods.compactMap { point in
        WorkbenchFormat.day(point.date).map {
          DashboardChartOutput.Point(id: point.label, date: $0, value: point.value)
        }
      }
      return DashboardChartOutput.Series(
        id: type, label: bookingLabel(type), points: points,
        color: [0x267b68, 0x71ad9a, 0xc38441, 0xd5a46f][position], width: 1.5,
        bar: true)
    }
    if asSum && !warnings.isEmpty {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Some trade amounts could not be valued for this chart.")),
        warnings: warnings)
    }
    return DashboardReportResult(
      report: .chart(
        DashboardChartOutput(series: chartSeries, warnings: warnings, usesCountValues: !asSum),
        isReturn: false)
    )
  }

  func eventsReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let types = Set(
      (widget.configuration["EVENT_TYPE"] ?? "").split(separator: ",").map(String.init))
    let descending = widget.configuration["SORT_DIRECTION"] == "DESCENDING"
    var events: [(security: Security, event: SecurityEvent)] = []
    for security in document.securities where !hiddenSecurities.contains(security.id) {
      for event in security.events ?? []
      where event.date > interval.start && event.date <= interval.end {
        if kind == .dividendEvents && event.type != "DIVIDEND_PAYMENT" { continue }
        if !types.isEmpty && !types.contains(event.type) { continue }
        events.append((security, event))
      }
    }
    events.sort { descending ? $0.event.date > $1.event.date : $0.event.date < $1.event.date }
    let rows = events.prefix(100)
    return DashboardReportResult(
      report: .rows(
        rows.map { security, event in
          DashboardReportRow(
            title: "\(WorkbenchFormat.dayLabel(event.date)) · \(security.name)",
            value: DashboardNumber(
              value: event.amount.flatMap(Double.init),
              style: .quote(event.currency ?? security.currency),
              detail: event.details ?? event.type))
        }))
  }

}
