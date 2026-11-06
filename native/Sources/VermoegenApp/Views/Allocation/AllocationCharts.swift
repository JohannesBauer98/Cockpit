import Charts
import Foundation
import SwiftUI

enum AllocationStyle {
  static let accent = Color(red: 0.13, green: 0.34, blue: 0.23)
  static let holdingColors = [
    WorkbenchStyle.adaptive(light: (0.13, 0.34, 0.23), dark: (0.27, 0.58, 0.39)),
    WorkbenchStyle.adaptive(light: (0.23, 0.46, 0.31), dark: (0.38, 0.69, 0.52)),
    WorkbenchStyle.adaptive(light: (0.33, 0.53, 0.24), dark: (0.48, 0.70, 0.34)),
    WorkbenchStyle.adaptive(light: (0.44, 0.61, 0.27), dark: (0.60, 0.76, 0.39)),
    WorkbenchStyle.adaptive(light: (0.58, 0.69, 0.42), dark: (0.72, 0.81, 0.53)),
    WorkbenchStyle.adaptive(light: (0.29, 0.59, 0.40), dark: (0.54, 0.78, 0.62)),
    WorkbenchStyle.adaptive(light: (0.66, 0.77, 0.55), dark: (0.77, 0.87, 0.68)),
  ]
  static let other = WorkbenchStyle.adaptive(light: (0.66, 0.67, 0.66), dark: (0.53, 0.55, 0.54))
}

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
  var totalLabel = L10n.text("Total")
  var height: CGFloat = 180
  var emphasizesTotal = false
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
        angle: .value(L10n.text("Value"), slice.plottedAmount),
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
          let showsEmphasizedTotal = emphasizesTotal && selected == nil
          let amount = Text(
            selected?.money(currency)
              ?? total.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
          )
          .font(showsEmphasizedTotal ? .title2.weight(.semibold) : .headline)
          .monospacedDigit().lineLimit(1)
          VStack(spacing: 3) {
            if showsEmphasizedTotal { amount }
            Text(selected?.title ?? totalLabel)
              .font(showsEmphasizedTotal ? .caption : .caption2.weight(.medium))
              .foregroundStyle(.secondary)
              .lineLimit(2)
            if !showsEmphasizedTotal { amount }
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
