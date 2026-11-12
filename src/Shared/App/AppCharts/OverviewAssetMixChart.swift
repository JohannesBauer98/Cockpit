import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

package struct OverviewAssetMixChart: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  private let overview: Overview

  package init(overview: Overview) { self.overview = overview }

  package var body: some View {
    let rows = [
      (L10n.text("Securities"), WorkbenchFormat.decimal(overview.securitiesValue), WorkbenchChartStyle.primary),
      (L10n.text("Accounts"), WorkbenchFormat.decimal(overview.cashValue), WorkbenchChartStyle.muted)
    ]
    let amounts = rows.compactMap { $0.1 }
    if hidesFinancialValues || (amounts.count == rows.count && amounts.allSatisfy { $0 >= 0 }
      && WorkbenchFormat.decimal(overview.totalValue).map { $0 > 0 } == true) {
      AllocationRingChart(slices: rows.compactMap { title, amount, color in
        guard let amount, amount > 0 else { return nil }
        return AllocationRingChart.Slice(id: title, title: title, amount: amount, color: color)
      }, currency: overview.baseCurrency, title: L10n.text("Asset Mix"), height: 114)
    }
  }
}
