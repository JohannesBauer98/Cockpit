import PaymentsState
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
  @Environment(\.previewsReportLoading) private var previewsReportLoading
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
  @State private var selectedPeriod: String?
  @State private var matrixWidth: CGFloat = 700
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
  private var pending: Bool { previewsReportLoading || completed != key }
  private var showsCumulative: Bool { cumulative && grouping != .year }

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
    ) {
      ReportScopePicker(model: model)
    }
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        controls
        Spacer(minLength: 8)
        reportControls
      }
      VStack(alignment: .leading, spacing: 8) {
        controls
        HStack(spacing: 8) { reportControls }
      }
    }
    if [.trades, .all].contains(mode) {
      Text(
        L10n.text(
          "FIFO and moving average account for multiple entry lots, partial sales and foreign currencies. Portfolio transfers of short positions are excluded. The moving average excludes trades that are entirely short and may reject mixed cases."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if pending {
      loadingResults
    } else if let error {
      paymentResultPanel {
        DataWarnings(title: L10n.text("Could Not Calculate Payments"), messages: [error])
      }
    } else if let report, let options = reportOptions, let start = options.from {
      let matrix = presentation(report, from: start, to: options.date)
      DataWarnings(title: L10n.text("Payment Notes"), messages: report.warnings)
      if matrix.totals.isEmpty {
        paymentResultPanel {
          EmptyPanel(
            L10n.text("No Payments in This Period"),
            L10n.text(
              "Choose another payment type, period or reporting scope."),
            symbol: "banknote"
          )
        }
      } else {
        results(report, matrix: matrix)
      }
    }
    Color.clear.frame(height: 0)
      .task(id: key) { await load() }
      .onChange(of: grouping) { _, _ in previousPage = 0 }
  }

  @ViewBuilder private var loadingResults: some View {
    switch view {
    case .chart:
      paymentChartPanel {
        ChartLoadingPlaceholder(height: PaymentsChart.plotHeight(cumulative: showsCumulative),
          legendItems: showsCumulative ? 2 : 0)
      }
    case .matrix:
      Panel {
        VStack(alignment: .leading, spacing: 10) {
          PanelTitle(title: L10n.text("Payment Matrix")) {
            MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Payment Matrix"))) {
              displayOptions
            }
          }
          ReportTableLoading(titles: [L10n.text("Asset"), "", "", "", L10n.text("Total", key: "report.sum")],
            rowCount: 6, rowHeight: 30)
        }.padding(14)
      }
    case .calendar:
      Panel {
        VStack(alignment: .leading, spacing: 11) {
          PanelTitle(title: L10n.text("Payment Calendar"),
            subtitle: L10n.text("Monthly totals in the selected report")) {
            HStack {
              Text(L10n.text("Calendar Year"))
              LoadingBar(width: 46)
            }.foregroundStyle(.secondary)
          }
          PaymentCalendarGrid.loading()
        }.padding(14)
      }
    case .bookings:
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(L10n.text("Related Transactions")).padding([.horizontal, .top], 14)
          ReportTableLoading(titles: BookingTable.loadingColumns, rowCount: 6, rowHeight: 36)
        }
      }
    }
  }

  @ViewBuilder private var reportControls: some View {
    if mode.usesGross {
      Toggle(L10n.text("Gross"), isOn: $gross).help(L10n.text("Income before fees and taxes"))
    }
    PeriodPicker(model: model)
  }

  @ViewBuilder private var controls: some View {
    Picker(L10n.text("Payment Type"), selection: $mode) {
      ForEach(PaymentMode.allCases, id: \.self) { Text($0.title).tag($0) }
    }.frame(maxWidth: 200)
    Picker(L10n.text("Payment View"), selection: $view) {
      ForEach(Presentation.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 340)
  }

  @ViewBuilder private func results(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    switch view {
    case .chart: chartPanel(matrix, currency: report.currency)
    case .matrix:
      WorkbenchColumns(minimumPrimaryWidth: 700, secondaryWidth: 330) {
        matrixPanel(matrix, currency: report.currency)
        periodBookings(report, matrix: matrix)
      }
    case .calendar: calendarPanel(matrix, currency: report.currency)
    case .bookings:
      let rows = model.document.transactions.filter { matrix.transactionIds.contains($0.id) }
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(
            L10n.text("Related Transactions"),
            L10n.text("%@ original transactions for this report", String(rows.count))
          )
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

  private func periodBookings(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    let period = matrix.periods.first { $0.id == selectedPeriod }
      ?? matrix.periods.last { (matrix.totals[$0.id] ?? .zero) != .zero }
      ?? matrix.periods.last
    let interval = period.flatMap {
      WorkbenchFormat.calendar.dateInterval(of: $0.grouping.component, for: $0.start)
    }
    let ids = Set(report.entries.compactMap { entry -> String? in
      guard let id = entry.transactionId, matrix.transactionIds.contains(id),
        let day = WorkbenchFormat.day(entry.date), let interval,
        day >= interval.start, day < interval.end else { return nil }
      return id
    })
    let rows = model.document.transactions.filter { ids.contains($0.id) }
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Related Transactions"),
          subtitle: L10n.text("%@ original transactions for this report", String(rows.count))
        ) {
          Picker(L10n.text("Period"), selection: Binding(
            get: { period?.id ?? "" }, set: { selectedPeriod = $0 })) {
            ForEach(matrix.periods) { Text($0.label).tag($0.id) }
          }.frame(maxWidth: 180)
        }.padding([.top, .horizontal], 14)
        Text(L10n.text("Original transaction amounts before report weighting and currency conversion."))
          .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
        if rows.isEmpty {
          EmptyPanel(L10n.text("No Related Transactions"),
            L10n.text("No original transactions in this period."))
        } else {
          ScrollView {
            VStack(alignment: .leading, spacing: 10) {
              ForEach(rows) { row in
                DisclosureGroup {
                  TransactionInspector(transaction: row, document: model.document, edit: edit)
                } label: {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(WorkbenchFormat.dayLabel(row.date) + " · " + bookingLabel(row.type))
                      .font(.caption).foregroundStyle(.secondary)
                    FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
                      .fontWeight(.medium).monospacedDigit()
                  }
                }
                Divider()
              }
            }.padding(14)
          }.frame(height: 360)
        }
      }
    }
  }

  private var displaySummary: String {
    var labels: [String] = []
    if view == .chart || view == .matrix { labels.append(L10n.legacyText(grouping.rawValue)) }
    if view == .chart && cumulative && grouping != .year {
      labels.append(L10n.text("Cumulative by Year"))
    }
    return labels.joined(separator: " · ")
  }

  @ViewBuilder private var displayOptions: some View {
    if view == .chart || view == .matrix {
      Picker(L10n.text("Grouping"), selection: $grouping) {
        ForEach(PaymentGrouping.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }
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
    return paymentChartPanel(subtitle: L10n.text("Total in Period · %@", total)) {
      PaymentsChart(
        matrix: matrix, grouping: grouping, currency: currency,
        cumulative: showsCumulative)
    }
  }

  private func paymentChartPanel<Content: View>(
    subtitle: String? = nil, @ViewBuilder content: () -> Content
  ) -> some View {
    let body = content()
    return Panel {
      VStack(alignment: .leading, spacing: 11) {
        ChartPanelHeader {
          PanelTitle(mode.title, subtitle)
        } controls: {
          ChartSettingsMenu(selection: displaySummary) { displayOptions }
        }
        body
      }.padding(14)
    }
  }

  @ViewBuilder private func paymentResultPanel<Content: View>(
    @ViewBuilder content: () -> Content
  ) -> some View {
    if view == .chart {
      paymentChartPanel(content: content)
    } else {
      let body = content()
      Panel { body }
    }
  }

  private func matrixPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    // Include native cell padding and the asset/total columns when choosing a page.
    let pageSize = max(1, min(PaymentMatrixTable.pageSize, Int((matrixWidth - 420) / 95)))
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
    .background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in
          matrixWidth = width
        }
      }
    }
  }

  private func calendarPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    let calendar = WorkbenchFormat.calendar
    let years = Set(matrix.periods.map { calendar.component(.year, from: $0.start) }).sorted()
    let year = selectedYear.flatMap { years.contains($0) ? $0 : nil } ?? years.last ?? 0
    let months = matrix.periods.filter { calendar.component(.year, from: $0.start) == year }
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
        }
        PaymentCalendarGrid(matrix: matrix, months: months, currency: currency)
      }.padding(14)
    }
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
