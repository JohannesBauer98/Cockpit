import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhonePayments: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  let push: (PhoneRoute) -> Void
  @State private var mode: PaymentMode = .earnings
  @State private var gross = true
  @State private var view: Presentation
  @State private var grouping: PaymentGrouping = .month
  @State private var cumulative = false
  @State private var consolidateRetired = false
  @State private var year: Int?
  @State private var showsReportSettings = false

  @State private var completed: Query?
  @State private var report: Result?
  @State private var reportError: String?

  private struct Query: Equatable, Sendable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let mode: PaymentMode
    let gross: Bool
  }

  private struct Result: Sendable {
    let payments: PaymentReport
    let from: String
    let to: String
  }

  private enum Presentation: String, CaseIterable {
    case chart = "Verlauf"
    case matrix = "Matrix"
    case calendar = "Kalender"
    case bookings = "Buchungen"
    var title: String { L10n.legacyText(rawValue) }
  }

  private var showsCumulative: Bool { cumulative && grouping != .year }

  init(push: @escaping (PhoneRoute) -> Void, showsMatrix: Bool = false) {
    self.push = push
    _view = State(initialValue: showsMatrix ? .matrix : .chart)
  }

  var body: some View {
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options,
      mode: mode, gross: gross)
    VStack(alignment: .leading, spacing: 8) {
      PhoneControlGroup {
        paymentModeMenu
        PhoneReportPeriodControl(fillsWidth: true, appearance: .compactGlass)
          .accessibilityIdentifier("phone.payments.period")
        PhoneChartReportSettingsButton { showsReportSettings = true }
          .accessibilityIdentifier("phone.analysis.settings")
      }
      PhoneReportScopeCaption()
      PhoneSegmentedControl(title: L10n.text("Payment View"), options: Presentation.allCases,
        selection: $view, compact: true) { $0.title }
        .accessibilityIdentifier("phone.payments.presentation")
      PhoneDividendRefresh(securityID: nil)
      if previewsReportLoading || completed != query {
        loadingResults
      } else if let report {
        results(report.payments, matrix: makeMatrix(report.payments, from: report.from, to: report.to))
        if !report.payments.warnings.isEmpty {
          PhoneMessages(title: L10n.text("Payment Notes"), messages: report.payments.warnings,
            symbol: "exclamationmark.triangle")
        }
      } else {
        if view == .chart {
          paymentChartCard { paymentError }
        } else {
          paymentError
        }
      }
    }
    .sheet(isPresented: $showsReportSettings) { PhoneReportSettingsSheet() }
    .task(id: query) {
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let result = try await calculateReport {
          let context = try request.prepare()
          let options = reportOptionsWithStart(context)
          guard let from = options.from else {
            throw ViewInputError(L10n.text("The start of the reporting period is unknown."))
          }
          let payments = try calculatePayments(context.document, options: options, mode: query.mode, gross: query.gross)
          return Result(payments: payments, from: from, to: options.date)
        }
        guard !Task.isCancelled else { return }
        report = result
        reportError = nil
      } catch {
        guard !Task.isCancelled else { return }
        report = nil
        reportError = error.localizedDescription
      }
      completed = query
    }
  }

  @ViewBuilder private var loadingResults: some View {
    switch view {
    case .chart:
      paymentChartCard(isLoading: true) {
        ChartLoadingPlaceholder(height: PaymentsChart.plotHeight(cumulative: showsCumulative),
          showsDetails: false, legendItems: showsCumulative ? 2 : 0)
      }
    case .matrix:
      matrixControls
      PhoneMetric(title: L10n.text("Total"), value: "", isLoading: true)
      PhoneCard { PhoneLoadingRows(count: 6, loadingLabel: L10n.text("Calculating Payments")) }
    case .calendar:
      PhoneCard {
        PhoneRow(title: L10n.text("Year"), isValueLoading: true)
        PaymentCalendarGrid.loading(minimumCellWidth: 106).padding([.horizontal, .bottom], 13)
      }
    case .bookings:
      PhoneSection(L10n.text("Related Transactions")) {
        PhoneCard { PhoneLoadingRows(count: 6, rowHeight: 58, loadingLabel: L10n.text("Calculating Payments")) }
      }
    }
  }

  private var matrixControls: some View {
    PhoneCard {
      groupingPicker.phoneControlRow()
      Divider()
      Toggle(L10n.text("Group Inactive Assets"), isOn: $consolidateRetired).phoneControlRow()
    }
  }

  private var paymentError: some View {
    PhoneMessages(title: L10n.text("Could Not Calculate Payments"),
      messages: reportError.map { [$0] } ?? [], symbol: "exclamationmark.triangle")
  }

  private var paymentModeMenu: some View {
    Menu {
      Picker(L10n.text("Payment Type"), selection: $mode) {
        ForEach(PaymentMode.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      if mode.usesGross {
        Section {
          Picker(L10n.text("Amount"), selection: $gross) {
            Text(L10n.text("Gross")).tag(true)
            Text(L10n.text("Net")).tag(false)
          }
        }
      }
    } label: {
      let title = mode.usesGross && !gross ? L10n.text("%@ · Net", mode.title) : mode.title
      PhoneCompactLabel(title: title, symbol: "banknote", menuChevron: true,
        fillsWidth: true, glassCornerRadius: 14)
    }
    .accessibilityLabel(L10n.text("Payment Type"))
    .accessibilityValue(mode.usesGross
      ? mode.title + ", " + L10n.text(gross ? "Gross" : "Net") : mode.title)
  }

  private var groupingTitle: String {
    switch grouping {
    case .month: L10n.text("Monthly")
    case .quarter: L10n.text("Quarterly")
    case .year: L10n.text("Yearly")
    }
  }

  private var groupingPicker: some View {
    Picker(L10n.text("Grouping"), selection: $grouping) {
      ForEach(PaymentGrouping.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
    }
  }

  private func paymentChartCard<Content: View>(
    total: String? = nil, isLoading: Bool = false, @ViewBuilder content: () -> Content
  ) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 8) {
        PhonePanelHeading(title: L10n.text("%@ over time", mode.title))
        PhoneControlGroup {
          if total != nil || isLoading {
            PhoneMetric(title: L10n.text("Total"), value: total ?? "", isLoading: isLoading,
              valueFont: .title2.weight(.semibold))
          }
          chartSettings
        }
        content()
      }.padding(.horizontal, 13).padding(.vertical, 8)
    }
  }

  private var chartSettings: some View {
    Menu {
      groupingPicker
      if grouping != .year {
        Toggle(L10n.text("Cumulative by Year"), isOn: $cumulative)
      }
    } label: {
      PhoneCompactLabel(title: groupingTitle, symbol: "slider.horizontal.3", compact: true,
        menuChevron: true, glassCornerRadius: 14)
    }
    .accessibilityLabel(L10n.text("Chart Settings"))
    .accessibilityValue(groupingTitle)
    .accessibilityIdentifier("phone.payments.chart-settings")
  }

  private func makeMatrix(_ report: PaymentReport, from: String, to: String) -> PaymentMatrix {
    let document = model.document
    let retired = view == .matrix && consolidateRetired
      ? Set(document.securities.filter { $0.retired == true }.map(\.id) +
            document.accounts.filter { $0.retired == true }.map(\.id)) : []
    return PaymentMatrix(report.entries.map {
      PaymentSample(vehicleId: $0.vehicleId, date: $0.date, amount: $0.amount, transactionId: $0.transactionId)
    }, from: from, to: to, grouping: view == .calendar ? .month : grouping,
       names: ledgerNames(document), retired: retired, hidden: visibility.hiddenSecurityIDs(in: document))
  }

  @ViewBuilder private func results(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    if matrix.totals.isEmpty {
      if view == .chart {
        paymentChartCard {
          EmptyPanel(L10n.text("No Payments in This Period"),
            L10n.text("Select another period or payment type."), symbol: "banknote")
        }
      } else {
        PhoneEmpty(title: L10n.text("No Payments in This Period"), symbol: "banknote")
      }
    } else {
      switch view {
      case .chart:
        paymentChartCard(total: matrix.total.formatted(report.currency)) {
          PaymentsChart(matrix: matrix, grouping: grouping, currency: report.currency,
            cumulative: showsCumulative, showsInspectionHint: false)
        }
      case .matrix:
        matrixControls
        PhoneRow(title: L10n.text("Total"), value: matrix.total.formatted(report.currency))
        PhoneCSVExport(title: L10n.text("Export CSV"), filename: "Cockpit-Payments.csv") {
          matrix.csv(report.currency)
        }
        ForEach(matrix.rows) { row in
          PhoneSection(row.displayName) {
            PhoneCard {
              ForEach(matrix.periods.filter { row.cells[$0.id] != nil }) { period in
                PhoneRow(title: period.label, value: row.cells[period.id]?.formatted(report.currency))
              }
              PhoneRow(title: L10n.text("Total"), value: row.total.formatted(report.currency))
            }
          }
        }
      case .calendar:
        let calendar = WorkbenchFormat.calendar
        let years = Set(matrix.periods.map { calendar.component(.year, from: $0.start) }).sorted(by: >)
        let selected = year.flatMap { years.contains($0) ? $0 : nil } ?? years.first
        if let selected {
          PhoneCard {
            Picker(L10n.text("Year"), selection: Binding(get: { selected }, set: { year = $0 })) {
              ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.payments.year")
            PaymentCalendarGrid(matrix: matrix,
              months: matrix.periods.filter { calendar.component(.year, from: $0.start) == selected },
              currency: report.currency, minimumCellWidth: 106)
              .padding([.horizontal, .bottom], 13)
          }
        }
      case .bookings:
        PhoneSection(L10n.text("Related Transactions")) {
          PhoneBookingRows(rows: model.document.transactions.filter { matrix.transactionIds.contains($0.id) }
            .sorted { $0.date > $1.date }, push: push)
        }
      }
    }
  }
}
