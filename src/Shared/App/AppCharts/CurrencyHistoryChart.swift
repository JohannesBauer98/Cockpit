import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

package struct CurrencyHistoryChart: View {
  package static let plotHeight: CGFloat = 244
  package let rows: [CurrencyRateObservation]
  package let pair: CurrencyPair

  package var body: some View {
    let points = CurrencyRateSeries.chartSamples(rows).compactMap { row in
      WorkbenchFormat.day(row.id).map { day in
        PriceHistoryChart.Point(
          date: day, value: row.value, detail: formattedReferenceRate(row.rate))
      }
    }
    PriceHistoryChart(
      points: points,
      valueLabel: L10n.text("%@ per %@", pair.quote, pair.base),
      chartLabel: L10n.text("Exchange rate history for %@", pair.label),
      height: Self.plotHeight)
  }

  package init(rows: [CurrencyRateObservation], pair: CurrencyPair) {
    self.rows = rows
    self.pair = pair
  }
}
