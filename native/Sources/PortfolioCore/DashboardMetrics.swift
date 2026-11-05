import Foundation

public struct DashboardRiskMetrics: Sendable, Equatable {
  public var sharpeRatio: Double?
  public var turnoverPercent: Double?
  public var warnings: [String]
}
/// Risk-free rate is specified in percentage points, e.g. 2.5 for 2.5% per year.
public func calculateDashboardRiskMetrics(
  _ overview: Overview, riskFreeRatePercent: Double = 0, calendar: String = "default"
) -> DashboardRiskMetrics {
  let risk = calculateRisk(overview.timeline, calendar: calendar)
  var warnings = risk.warnings
  let sharpe: Double?
  if let irr = overview.irr, let volatility = risk.annualizedVolatilityPercent, volatility > 0,
    riskFreeRatePercent.isFinite
  {
    sharpe = (irr - riskFreeRatePercent) / volatility
  } else {
    sharpe = nil
    warnings.append("Sharpe Ratio ist ohne Rendite und positive Volatilität nicht bestimmbar.")
  }
  let turnover: Double?
  if overview.timeline.isEmpty
    || overview.timeline.contains(where: { $0.buys == nil || $0.sells == nil })
  {
    turnover = nil
    warnings.append("Umschlagsrate ist ohne vollständige Tagesumsätze nicht bestimmbar.")
  } else {
    let count = Double(overview.timeline.count)
    let average = overview.timeline.reduce(0) { $0 + $1.value } / count
    let buys = overview.timeline.reduce(0) { $0 + ($1.buys ?? 0) }
    let sells = overview.timeline.reduce(0) { $0 + ($1.sells ?? 0) }
    turnover = average > 0 ? min(buys, sells) / average * 100 : 0
  }
  return DashboardRiskMetrics(
    sharpeRatio: sharpe, turnoverPercent: turnover, warnings: Array(Set(warnings)).sorted())
}
/// PP stores the risk-free rate as a fractional annual return; absence or malformed text defaults to zero.
public func riskFreeRatePercent(_ document: PortfolioDocument) -> Double? {
  guard let text = document.properties?["risk-free-rate-of-return"] else { return 0 }
  guard let value = Double(text) else { return 0 }
  return value.isFinite ? value * 100 : nil
}
