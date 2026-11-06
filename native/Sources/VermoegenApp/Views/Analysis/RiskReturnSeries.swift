import Foundation
import PortfolioCore

enum RiskReturnMetric: String, CaseIterable, Identifiable {
  case twr = "TWR"
  case irr = "IZF"
  var id: Self { self }
  var title: String {
    self == .twr ? L10n.text("Time-Weighted Rate of Return") : L10n.text("Internal Rate of Return")
  }
}

enum RiskMeasure: String, CaseIterable, Identifiable {
  case volatility = "Volatilität"
  case downside = "Semivolatilität"
  var id: Self { self }
}

struct RiskReturnSeries: Identifiable, Sendable {
  enum Kind: String, Sendable {
    case portfolio = "Portfolio"
    case security = "Wertpapier"
    case benchmark = "Benchmark"
  }

  let id: String
  let name: String
  let kind: Kind
  let securityId: String?
  let twr: Double?
  let irr: Double?
  let risk: RiskMetrics

  static func portfolio(_ value: Overview, name: String, risk: RiskMetrics) -> Self {
    Self(
      id: "portfolio", name: name, kind: .portfolio, securityId: nil,
      twr: value.twr, irr: value.irr, risk: risk)
  }

  func point(returns: RiskReturnMetric, measure: RiskMeasure) -> RiskReturnPoint? {
    let volatility =
      measure == .volatility ? risk.periodVolatilityPercent : risk.downsideDeviationPercent
    let performance = returns == .twr ? twr : irr
    guard let volatility, let performance, volatility.isFinite, performance.isFinite else {
      return nil
    }
    return RiskReturnPoint(series: self, volatility: volatility, performance: performance)
  }
}

struct RiskReturnPoint: Identifiable {
  let series: RiskReturnSeries
  let volatility: Double
  let performance: Double
  var id: String { series.id }
}

struct RiskReturnComparisons: Sendable {
  var series: [RiskReturnSeries] = []
  var warnings: [String] = []
}

func loadRiskReturnComparisons(
  _ document: PortfolioDocument, options: OverviewOptions, includeSecurities: Bool,
  benchmarkId: String?, securityIDs: Set<String>? = nil
) -> RiskReturnComparisons {
  var result = RiskReturnComparisons()
  if includeSecurities {
    do {
      let items = try calculateSecurityPerformance(document, options: options)
      for item in items where securityIDs?.contains(item.securityId) != false {
        result.series.append(
          RiskReturnSeries(
            id: "security/\(item.securityId)", name: item.name, kind: .security,
            securityId: item.securityId, twr: item.twr, irr: item.irr, risk: item.risk))
        result.warnings.append(
          contentsOf: (item.warnings + item.risk.warnings).map { "\(item.name) · \($0)" })
      }
    } catch {
      result.warnings.append(
        L10n.text("Security Comparison · %@", error.localizedDescription))
    }
  }
  if let benchmarkId, options.from != nil,
    let security = document.securities.first(where: { $0.id == benchmarkId })
  {
    do {
      let benchmark = try calculateBenchmark(document, securityId: benchmarkId, options: options)
      let risk = calculateBenchmarkRisk(benchmark)
      result.series.append(
        RiskReturnSeries(
          id: "benchmark/\(benchmarkId)", name: security.name, kind: .benchmark,
          securityId: benchmarkId, twr: benchmark.changePercent,
          irr: benchmark.annualizedReturnPercent, risk: risk))
      result.warnings.append(contentsOf: risk.warnings.map { "\(security.name) · \($0)" })
    } catch {
      result.warnings.append("\(security.name) · \(error.localizedDescription)")
    }
  }
  return result
}
