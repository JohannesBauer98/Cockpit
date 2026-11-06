import Charts
import Foundation
import SwiftUI

struct AllocationRingChart: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  struct Slice: Identifiable {
    let id: String
    let title: String
    let amount: Decimal
    let color: Color

    var plottedAmount: Double { NSDecimalNumber(decimal: amount).doubleValue }

    func money(_ currency: String) -> String {
      amount.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
    }
  }

  let slices: [Slice]
  let currency: String
  let title: String
  var totalLabel = L10n.text("Gesamt")
  var height: CGFloat = 180
  @State private var selection = ChartSelection<String>()

  private let innerRadius: CGFloat = 0.70
  private let outerRadius: CGFloat = 0.96

  var body: some View {
    FinancialContent(minHeight: height) { chart }
      .onChange(of: slices.map(\.id)) { _, _ in selection.reset() }
      .onChange(of: currency) { _, _ in selection.reset() }
      .onChange(of: hidesFinancialValues) { _, _ in selection.reset() }
  }

  private var chart: some View {
    let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
    let selected = slices.first { $0.id == selection.value }
    return Chart(slices) { slice in
      SectorMark(
        angle: .value(L10n.text("Wert"), slice.plottedAmount),
        innerRadius: .ratio(innerRadius),
        outerRadius: .ratio(outerRadius),
        angularInset: slices.count == 1 ? 0 : 1
      )
      .cornerRadius(2)
      .foregroundStyle(slice.color.opacity(selected == nil || selected?.id == slice.id ? 1 : 0.32))
      .accessibilityLabel(slice.title)
      .accessibilityValue("\(slice.money(currency)), \(share(slice, total: total))")
    }
    .chartLegend(.hidden)
    .chartBackground { proxy in
      GeometryReader { geometry in
        if let anchor = proxy.plotFrame {
          let plot = geometry[anchor]
          let hole = min(plot.width, plot.height) * innerRadius * outerRadius
          VStack(spacing: 3) {
            Text(selected?.title ?? totalLabel)
              .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
              .lineLimit(2)
            Text(
              selected?.money(currency)
                ?? total.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
            )
            .font(.headline).monospacedDigit().lineLimit(1)
            if let selected {
              Text(share(selected, total: total))
                .font(.caption2.weight(.semibold)).monospacedDigit()
                .foregroundStyle(.secondary)
            }
          }
          .multilineTextAlignment(.center)
          .minimumScaleFactor(0.55)
          .frame(width: hole * 0.86)
          .position(x: plot.midX, y: plot.midY)
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    .chartPointerSelection($selection) { proxy, point, size in
      let radius = min(size.width, size.height) * outerRadius / 2
      let distance = hypot(point.x - size.width / 2, point.y - size.height / 2)
      guard distance >= radius * innerRadius, distance <= radius else { return nil }
      if slices.count == 1 { return slices.first?.id }
      guard let value = proxy.value(atAngle: proxy.angle(at: point), as: Double.self) else {
        return nil
      }
      var upperBound = 0.0
      return slices.first { slice in
        upperBound += slice.plottedAmount
        return value < upperBound
      }?.id ?? slices.last?.id
    }
    .frame(height: height)
    .accessibilityLabel(title)
  }

  private func share(_ slice: Slice, total: Decimal) -> String {
    WorkbenchFormat.percent(
      total > 0 ? NSDecimalNumber(decimal: slice.amount / total * 100).doubleValue : nil)
  }
}
