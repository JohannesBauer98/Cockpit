import AppContracts
import AppPresentation
import PaymentsState
import SwiftUI

package struct PaymentCalendarGrid: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let matrix: PaymentMatrix
  let months: [PaymentPeriod]
  let currency: String
  let minimumCellWidth: CGFloat

  package init(matrix: PaymentMatrix, months: [PaymentPeriod], currency: String,
               minimumCellWidth: CGFloat = 112) {
    self.matrix = matrix
    self.months = months
    self.currency = currency
    self.minimumCellWidth = minimumCellWidth
  }

  package var body: some View {
    let largest = months.compactMap { (matrix.totals[$0.id] ?? .zero).decimal.map(abs) }.max() ?? 0
    Self.grid(minimumCellWidth: minimumCellWidth) {
      ForEach(months) { month in
        let cell = matrix.totals[month.id] ?? .zero
        if hidesFinancialValues {
          VStack(alignment: .leading, spacing: 3) {
            Text(month.label).font(.caption2).foregroundStyle(.secondary)
            FinancialValue(cell.formatted(currency)).font(.caption2.weight(.medium))
              .monospacedDigit()
          }
          .padding(.horizontal, 6).padding(.vertical, 5)
          .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
          .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 6))
          .accessibilityElement(children: .combine)
        } else {
          ChartHeatmapCell(
            title: month.label, value: cell.formatted(currency),
            tint: calendarTint(cell.decimal, maximum: largest),
            detail: calendarDetail(month, matrix: matrix, currency: currency),
            caption: month.label)
        }
      }
    }
  }

  package static func loading(minimumCellWidth: CGFloat = 112) -> some View {
    grid(minimumCellWidth: minimumCellWidth) {
      ForEach(0..<12) { _ in
        VStack(alignment: .leading, spacing: 5) {
          LoadingBar(width: 42, height: 6)
          LoadingBar(width: 62, height: 8)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
        .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 6))
      }
    }
    .accessibilityRepresentation { Text(L10n.text("Calculating Payments")) }
  }

  private static func grid<Content: View>(
    minimumCellWidth: CGFloat, @ViewBuilder content: () -> Content
  ) -> some View {
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: minimumCellWidth), spacing: 8)],
      alignment: .leading, spacing: 8, content: content)
  }

  private func calendarTint(_ amount: Decimal?, maximum: Decimal) -> Color {
    WorkbenchChartStyle.heatmapTint(
      amount.map { NSDecimalNumber(decimal: $0).doubleValue },
      scale: NSDecimalNumber(decimal: maximum).doubleValue)
  }

  private func calendarDetail(
    _ month: PaymentPeriod, matrix: PaymentMatrix, currency: String
  ) -> String? {
    let rows = matrix.rows.compactMap { row in
      row.cells[month.id].map { "\(row.displayName) · \($0.formatted(currency))" }
    }
    var details = Array(rows.prefix(5))
    if rows.count > 5 {
      details.append(L10n.text("%@ more assets", String(rows.count - 5)))
    }
    if matrix.hasHiddenRows {
      details.append(L10n.text("The total may include payments from hidden assets."))
    }
    return details.isEmpty ? nil : details.joined(separator: "\n")
  }
}
