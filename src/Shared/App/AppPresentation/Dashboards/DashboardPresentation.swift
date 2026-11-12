import AppContracts
import Foundation
import PortfolioCore

package func widgetTitle(_ widget: DashboardWidget) -> String {
  widget.label ?? DashboardWidgetKind(rawValue: widget.type)?.label
    ?? L10n.text("Imported Element")
}

package func interval(for widget: DashboardWidget, dashboard: Dashboard?, date: Date)
  -> DashboardInterval?
{
  let code =
    widget.configuration["REPORTING_PERIOD"] ?? dashboard?.configuration["REPORTING_PERIOD"]
    ?? "L1Y0"
  guard let kind = DashboardWidgetKind(rawValue: widget.type) else { return nil }
  if kind == .earnings {
    let year = WorkbenchFormat.calendar.component(.year, from: date)
    return DashboardInterval(start: "\(year - 1)-12-31", end: "\(year)-12-31")
  }
  if kind == .holdingsChart || kind == .latestPrice || kind == .website || kind == .dividendEvents
    || kind == .limitExceeded || kind == .followUp
  {
    let day = WorkbenchFormat.iso(date)
    return DashboardInterval(start: day, end: day)
  }
  if kind.isEarningsChart {
    let year = WorkbenchFormat.calendar.component(.year, from: date)
    let first =
      widget.configuration["START_YEAR"].flatMap(Int.init)
      ?? (year - (kind == .yearlyEarnings ? 10 : 4))
    guard (1900...year).contains(first) else { return nil }
    return DashboardInterval(start: "\(first - 1)-12-31", end: WorkbenchFormat.iso(date))
  }
  guard let interval = DashboardInterval.parse(code, relativeTo: date) else {
    return nil
  }
  return kind.needsCompleteMonths
    ? interval.completeMonths() : interval
}

package func formatDashboardNumber(_ number: DashboardNumber) -> String {
  if case .text(let label) = number.style { return label }
  guard let value = number.value else { return "—" }
  if value.isInfinite { return value < 0 ? "−∞" : "∞" }
  guard value.isFinite else { return "—" }
  switch number.style {
  case .currency(let currency): return WorkbenchFormat.money(value, currency)
  case .percentage: return WorkbenchFormat.percent(value)
  case .ratio:
    return value.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
  case .rate:
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
  case .days:
    return value.formatted(.number.precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
      + L10n.text(" days")
  case .years:
    return value.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
      + L10n.text(" years")
  case .count:
    return value.formatted(.number.precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
  case .quote(let currency):
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
      + " " + currency
  case .text(let label): return label
  }
}
