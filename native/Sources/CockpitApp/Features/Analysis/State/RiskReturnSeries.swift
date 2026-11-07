import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore

package enum RiskReturnMetric: String, CaseIterable, Identifiable {
  case twr = "TWR"
  case irr = "IZF"
  package var id: Self { self }
  package var title: String {
    self == .twr ? L10n.text("Time-Weighted Rate of Return") : L10n.text("Internal Rate of Return")
  }
}

package enum RiskMeasure: String, CaseIterable, Identifiable {
  case volatility = "Volatilität"
  case downside = "Semivolatilität"
  package var id: Self { self }
}

package struct RiskReturnSeries: Identifiable, Sendable {
  package enum Kind: String, Sendable {
    case portfolio = "Portfolio"
    case security = "Wertpapier"
    case benchmark = "Benchmark"
  }

  package let id: String
  package let name: String
  package let kind: Kind
  package let securityId: String?
  package let twr: Double?
  package let irr: Double?
  package let risk: RiskMetrics

  package static func portfolio(_ value: Overview, name: String, risk: RiskMetrics) -> Self {
    Self(
      id: "portfolio", name: name, kind: .portfolio, securityId: nil,
      twr: value.twr, irr: value.irr, risk: risk)
  }

  package func point(returns: RiskReturnMetric, measure: RiskMeasure) -> RiskReturnPoint? {
    let volatility =
      measure == .volatility ? risk.periodVolatilityPercent : risk.downsideDeviationPercent
    let performance = returns == .twr ? twr : irr
    guard let volatility, let performance, volatility.isFinite, performance.isFinite else {
      return nil
    }
    return RiskReturnPoint(series: self, volatility: volatility, performance: performance)
  }

  package init(
    id: String, name: String, kind: Kind, securityId: String? = nil, twr: Double? = nil,
    irr: Double? = nil, risk: RiskMetrics
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.securityId = securityId
    self.twr = twr
    self.irr = irr
    self.risk = risk
  }
}

package struct RiskReturnPoint: Identifiable {
  package let series: RiskReturnSeries
  package let volatility: Double
  package let performance: Double
  package var id: String { series.id }

  package init(series: RiskReturnSeries, volatility: Double, performance: Double) {
    self.series = series
    self.volatility = volatility
    self.performance = performance
  }
}

package struct RiskReturnComparisons: Sendable {
  package var series: [RiskReturnSeries] = []
  package var warnings: [String] = []

  package init(series: [RiskReturnSeries] = [], warnings: [String] = []) {
    self.series = series
    self.warnings = warnings
  }
}

package func loadRiskReturnComparisons(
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
