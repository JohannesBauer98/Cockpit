import AppContracts
import AppInterface
import AppKit
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

package struct PaymentsPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let edit: (PortfolioCore.Transaction) -> Void
  package let onSecurity: (String) -> Void
  @State private var mode: PaymentMode = .earnings
  @State private var gross = true
  @State private var consolidateRetired = false
  @State private var grouping: PaymentGrouping = .month
  @State private var view: Presentation = .chart
  @State private var cumulative = false
  @State private var previousPage = 0
  @State private var selectedYear: Int?
  @State private var report: PaymentReport?
  @State private var reportOptions: OverviewOptions?
  @State private var completed: AnalysisKey?
  @State private var error: String?

  package init(
    model: FeatureModel, edit: @escaping (PortfolioCore.Transaction) -> Void,
    onSecurity: @escaping (String) -> Void, showsMatrix: Bool = false
  ) {
    self.model = model
    self.edit = edit
    self.onSecurity = onSecurity
    _view = State(initialValue: showsMatrix ? .matrix : .chart)
  }

  private var key: AnalysisKey { AnalysisKey(model, selection: "\(mode.rawValue)/\(gross)") }
  private var pending: Bool { completed != key }

  private enum Presentation: String, CaseIterable, Identifiable {
    case chart = "Verlauf"
    case matrix = "Matrix"
    case calendar = "Kalender"
    case bookings = "Buchungen"
    var id: Self { self }
  }

  package var body: some View {
    PageTitle(
      title: L10n.text("Payments"),
      subtitle: L10n.text("Income, costs and savings in the selected period.")
    ) { ReportScopePicker(model: model) }
    ViewThatFits(in: .horizontal) {
      HStack { controls }
      VStack(alignment: .leading) { controls }
    }
    if [.trades, .all].contains(mode) {
      Text(
        L10n.text(
          "FIFO and moving average account for multiple entry lots, partial sales and foreign currencies. Portfolio transfers of short positions are excluded. The moving average excludes trades that are entirely short and may reject mixed cases."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if !pending, let error {
      DataWarnings(title: L10n.text("Could Not Calculate Payments"), messages: [error])
    }
    if pending {
      Panel {
        ProgressView(L10n.text("Calculating Payments")).frame(
          maxWidth: .infinity, minHeight: 125)
      }
    } else if let report, let options = reportOptions, let start = options.from {
      let matrix = presentation(report, from: start, to: options.date)
      DataWarnings(title: L10n.text("Payment Notes"), messages: report.warnings)
      if matrix.totals.isEmpty {
        Panel {
          EmptyPanel(
            title: L10n.text("No Payments in This Period"),
            message: L10n.text(
              "Choose another payment type, period or reporting scope."),
            symbol: "banknote"
          ) {
            if mode.usesGross { displayMenu }
          }
        }
      } else {
        results(report, matrix: matrix)
      }
    }
    Color.clear.frame(height: 0)
      .task(id: key) { await load() }
      .onChange(of: grouping) { _, _ in previousPage = 0 }
  }

  @ViewBuilder private var controls: some View {
    Picker(L10n.text("Payment Type"), selection: $mode) {
      ForEach(PaymentMode.allCases, id: \.self) { Text($0.title).tag($0) }
    }.frame(maxWidth: 200)
    Picker(L10n.text("Payment View"), selection: $view) {
      ForEach(Presentation.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 340)
    Spacer(minLength: 0)
    PeriodPicker(model: model)
  }

  @ViewBuilder private func results(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    switch view {
    case .chart: chartPanel(matrix, currency: report.currency)
    case .matrix: matrixPanel(matrix, currency: report.currency)
    case .calendar: calendarPanel(matrix, currency: report.currency)
    case .bookings:
      let rows = model.document.transactions.filter { matrix.transactionIds.contains($0.id) }
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(
            title: L10n.text("Related Transactions"),
            subtitle: L10n.text("%@ original transactions for this report", String(rows.count))
          ) { if mode.usesGross { displayMenu } }
          .padding([.horizontal, .top], 14)
          if rows.isEmpty {
            EmptyPanel(
              L10n.text("No Related Transactions"),
              L10n.text("These payments have no transaction references."))
          } else {
            BookingTable(rows: rows, document: model.document, edit: edit)
          }
        }
      }
    }
  }

  private var displaySummary: String {
    var labels: [String] = []
    if view == .chart || view == .matrix { labels.append(L10n.legacyText(grouping.rawValue)) }
    if mode.usesGross { labels.append(gross ? L10n.text("Gross") : L10n.text("Net")) }
    if view == .chart && cumulative && grouping != .year {
      labels.append(L10n.text("Cumulative by Year"))
    }
    return labels.joined(separator: " · ")
  }

  private var displayMenu: some View {
    HStack(spacing: 6) {
      Text(displaySummary).font(.caption).foregroundStyle(.secondary)
      MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Payments"))) {
        displayOptions
      }
    }
  }

  @ViewBuilder private var displayOptions: some View {
    if view == .chart || view == .matrix {
      Picker(L10n.text("Grouping"), selection: $grouping) {
        ForEach(PaymentGrouping.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }
    }
    if mode.usesGross {
      Toggle(L10n.text("Gross"), isOn: $gross).help(L10n.text("Income before fees and taxes"))
    }
    if view == .chart && grouping != .year {
      Toggle(L10n.text("Cumulative by Year"), isOn: $cumulative)
    }
    if view == .matrix {
      Toggle(L10n.text("Group Inactive Assets"), isOn: $consolidateRetired)
    }
  }

  private func presentation(_ report: PaymentReport, from: String, to: String) -> PaymentMatrix {
    let document = model.document
    let hidden = visibility.hiddenSecurityIDs(in: document)
    let retired =
      consolidateRetired
      ? Set(
        document.securities.filter { $0.retired == true }.map(\.id)
          + document.accounts.filter { $0.retired == true }.map(\.id))
      : []
    return PaymentMatrix(
      report.entries.map {
        PaymentSample(
          vehicleId: $0.vehicleId, date: $0.date, amount: $0.amount, transactionId: $0.transactionId
        )
      }, from: from, to: to, grouping: view == .calendar ? .month : grouping,
      names: ledgerNames(document), retired: retired, hidden: hidden)
  }

  private func load() async {
    let key = key
    let request = ReportAnalysisRequest(model)
    let mode = mode
    let gross = gross
    error = nil
    do {
      let (calculated, options) = try await calculateReport {
        let context = try request.prepare()
        let options = reportOptionsWithStart(context)
        return (
          try calculatePayments(context.document, options: options, mode: mode, gross: gross),
          options
        )
      }
      report = calculated
      reportOptions = options
      previousPage = 0
    } catch let failure {
      if !Task.isCancelled {
        error = failure.localizedDescription
        report = nil
      }
    }
    if !Task.isCancelled { completed = key }
  }

  private func chartPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    let total = FinancialVisibility.display(
      matrix.total.formatted(currency), hidden: hidesFinancialValues)
    return Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          title: mode.title,
          subtitle: L10n.text("Total in Period · %@", total)
        ) {
          displayMenu
        }
        PaymentsChart(
          matrix: matrix, grouping: grouping, currency: currency,
          cumulative: cumulative && grouping != .year)
      }.padding(14)
    }
  }

  private func matrixPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    let pageSize = PaymentMatrixTable.pageSize
    let maxPage = max(0, (matrix.periods.count - 1) / pageSize)
    let page = min(previousPage, maxPage)
    let end = max(0, matrix.periods.count - page * pageSize)
    let start = max(0, end - pageSize)
    let periods = Array(matrix.periods[start..<end])
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Payment Matrix"),
          subtitle: matrix.hasHiddenRows
            ? L10n.text(
              "%@ visible assets · Total includes hidden assets",
              String(matrix.rows.count))
            : L10n.text(
              "%@ assets · Total covers the entire reporting period",
              String(matrix.rows.count))
        ) {
          HStack(spacing: 6) {
            Text(displaySummary).font(.caption).foregroundStyle(.secondary)
            MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Payment Matrix"))) {
              displayOptions
              Divider()
              Button {
                export(matrix, currency: currency)
              } label: {
                Label(L10n.text("Export Matrix as CSV …"), systemImage: "square.and.arrow.up")
              }
            }
          }
        }
        HStack {
          Spacer(minLength: 0)
          if maxPage > 0 {
            Button {
              previousPage = min(page + 1, maxPage)
            } label: {
              Label(L10n.text("Earlier Periods"), systemImage: "chevron.left")
            }.labelStyle(.iconOnly).disabled(page >= maxPage).help(L10n.text("Earlier Periods"))
            Text("\(maxPage - page + 1) / \(maxPage + 1)").monospacedDigit()
              .accessibilityLabel(
                L10n.text(
                  "Page %@ of %@", String(describing: maxPage - page + 1),
                  String(describing: maxPage + 1)))
            Button {
              previousPage = max(page - 1, 0)
            } label: {
              Label(L10n.text("Later Periods"), systemImage: "chevron.right")
            }.labelStyle(.iconOnly).disabled(page == 0).help(L10n.text("Later Periods"))
          }
        }
        PaymentMatrixTable(
          matrix: matrix, periods: periods, currency: currency,
          securities: model.document.securities, onSecurity: onSecurity)
      }.padding(14)
    }
  }

  private func calendarPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    let calendar = WorkbenchFormat.calendar
    let years = Set(matrix.periods.map { calendar.component(.year, from: $0.start) }).sorted()
    let year = selectedYear.flatMap { years.contains($0) ? $0 : nil } ?? years.last ?? 0
    let months = matrix.periods.filter { calendar.component(.year, from: $0.start) == year }
    let largest = months.compactMap { (matrix.totals[$0.id] ?? .zero).decimal.map(abs) }.max() ?? 0
    return Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          title: L10n.text("Payment Calendar"),
          subtitle: L10n.text("Monthly totals in the selected report")
        ) {
          Picker(
            L10n.text("Calendar Year"),
            selection: Binding(get: { year }, set: { selectedYear = $0 })
          ) {
            ForEach(years, id: \.self) { Text(String($0)).tag($0) }
          }.frame(maxWidth: 175)
          if mode.usesGross { displayMenu }
        }
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 112), spacing: 8)],
          alignment: .leading, spacing: 8
        ) {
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
      }.padding(14)
    }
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

  private func export(_ matrix: PaymentMatrix, currency: String) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Zahlungsmatrix.csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try matrix.csv(currency).write(to: url, atomically: true, encoding: .utf8)
      model.status = L10n.text("Payment matrix exported")
    } catch { model.error = error.localizedDescription }
  }

  package init(
    model: FeatureModel, edit: @escaping (PortfolioCore.Transaction) -> Void,
    onSecurity: @escaping (String) -> Void
  ) {
    self.model = model
    self.edit = edit
    self.onSecurity = onSecurity
  }
}

extension PaymentMode {
  fileprivate var title: String {
    switch self {
    case .dividends: L10n.text("Dividends")
    case .interest: L10n.text("Interest")
    case .earnings: L10n.text("Income")
    case .taxes: L10n.text("Taxes")
    case .fees: L10n.text("Fees")
    case .saving: L10n.text("Savings")
    case .trades: L10n.text("Trading Profit and Loss")
    case .all: L10n.text("Total", key: "report.sum")
    }
  }
  fileprivate var usesGross: Bool { [.dividends, .interest, .earnings].contains(self) }
}
