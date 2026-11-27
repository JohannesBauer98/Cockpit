import AppContracts
import AppPresentation
import Charts
import Foundation
import SwiftUI

package struct AllocationRingChart: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package struct Slice: Identifiable {
    package let id: String
    package let title: String
    package let amount: Decimal
    package let color: Color

    package var plottedAmount: Double { NSDecimalNumber(decimal: amount).doubleValue }

    package func money(_ currency: String) -> String {
      amount.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
    }

    package init(id: String, title: String, amount: Decimal, color: Color) {
      self.id = id
      self.title = title
      self.amount = amount
      self.color = color
    }
  }

  package let slices: [Slice]
  package let currency: String
  package let title: String
  package var totalLabel = L10n.text("Total")
  package var height: CGFloat = 180
  package var emphasizesTotal = false
  package var displaysPercentages = false
  package var centerValue: String? = nil
  @State private var localSelection = ChartSelection<String>()
  private let sharedSelection: Binding<ChartSelection<String>>?

  private let innerRadius: CGFloat
  private let outerRadius: CGFloat = 0.96

  private var selection: Binding<ChartSelection<String>> { sharedSelection ?? $localSelection }

  package var body: some View {
    FinancialContent(minHeight: height) { chart }
      .onChange(of: slices.map(\.id)) { _, _ in selection.wrappedValue.reset() }
      .onChange(of: slices.map(\.amount)) { _, _ in selection.wrappedValue.reset() }
      .onChange(of: currency) { _, _ in selection.wrappedValue.reset() }
      .onChange(of: hidesFinancialValues) { _, _ in selection.wrappedValue.reset() }
  }

  private var chart: some View {
    let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
    let selected = slices.first { $0.id == selection.wrappedValue.value }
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
      .accessibilityValue(
        displaysPercentages
          ? formattedValue(slice.amount)
          : "\(slice.money(currency)), \(share(slice, total: total))")
    }
    .chartLegend(.hidden)
    .chartBackground { proxy in
      GeometryReader { geometry in
        if innerRadius > 0, let anchor = proxy.plotFrame {
          let plot = geometry[anchor]
          let hole = min(plot.width, plot.height) * innerRadius * outerRadius
          let showsEmphasizedTotal = emphasizesTotal && selected == nil
          let amount = Text(
            selected.map { formattedValue($0.amount) } ?? centerValue ?? formattedValue(total)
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
            if let selected, !displaysPercentages {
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
    .chartPointerSelection(selection) { proxy, point, size in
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

  private func formattedValue(_ amount: Decimal) -> String {
    displaysPercentages
      ? WorkbenchFormat.percent(NSDecimalNumber(decimal: amount).doubleValue)
      : amount.formatted(.currency(code: currency).locale(WorkbenchFormat.locale))
  }

  package init(
    slices: [Slice], currency: String, title: String, totalLabel: String = L10n.text("Total"),
    height: CGFloat = 180, emphasizesTotal: Bool = false,
    displaysPercentages: Bool = false, centerValue: String? = nil, innerRadius: CGFloat = 0.70,
    selection: Binding<ChartSelection<String>>? = nil
  ) {
    self.slices = slices
    self.currency = currency
    self.title = title
    self.totalLabel = totalLabel
    self.height = height
    self.emphasizesTotal = emphasizesTotal
    self.displaysPercentages = displaysPercentages
    self.centerValue = centerValue
    self.innerRadius = innerRadius
    sharedSelection = selection
  }
}
