import AppKit
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PaymentsPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let edit: (PortfolioCore.Transaction) -> Void
  let onSecurity: (String) -> Void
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

  private var key: AnalysisKey { AnalysisKey(model, selection: "\(mode.rawValue)/\(gross)") }
  private var pending: Bool { completed != key }

  private enum Presentation: String, CaseIterable, Identifiable {
    case chart = "Verlauf"
    case matrix = "Matrix"
    case calendar = "Kalender"
    case bookings = "Buchungen"
    var id: Self { self }
  }

  var body: some View {
    PageTitle(
      title: L10n.text("Zahlungen"),
      subtitle: L10n.text("Erträge, Kosten und Sparbeträge im gewählten Zeitraum.")
    ) { ReportScopePicker(model: model) }
    ViewThatFits(in: .horizontal) {
      HStack { controls }
      VStack(alignment: .leading) { controls }
    }
    if [.trades, .all].contains(mode) {
      Text(
        L10n.text(
          """
          FIFO und gleitender Durchschnitt berücksichtigen mehrere Einstiegslose, Teilverkäufe und Fremdwährungen. \
          Depotüberträge von Shortpositionen sind ausgenommen. \
          Beim gleitenden Durchschnitt entfallen reine Short-Trades und gemischte Fälle können abgewiesen werden.
          """)
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if !pending, let error {
      DataWarnings(title: L10n.text("Zahlungen konnten nicht berechnet werden"), messages: [error])
    }
    if pending {
      Panel {
        ProgressView(L10n.text("Zahlungen werden berechnet")).frame(
          maxWidth: .infinity, minHeight: 125)
      }
    } else if let report, let options = reportOptions, let start = options.from {
      let matrix = presentation(report, from: start, to: options.date)
      DataWarnings(title: L10n.text("Hinweise zu Zahlungen"), messages: report.warnings)
      if matrix.totals.isEmpty {
        Panel {
          EmptyPanel(
            L10n.text("Keine Zahlungen im Zeitraum"),
            L10n.text(
              "Wähle eine andere Zahlungsart, einen Zeitraum oder einen anderen Berichtsbereich."),
            symbol: "banknote")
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
    Picker(L10n.text("Zahlungsart"), selection: $mode) {
      ForEach(PaymentMode.allCases, id: \.self) { Text($0.title).tag($0) }
    }.frame(maxWidth: 200)
    if mode.usesGross {
      Toggle(L10n.text("Brutto"), isOn: $gross).help(L10n.text("Erträge vor Gebühren und Steuern"))
    }
    Spacer(minLength: 0)
    PeriodPicker(model: model)
  }

  @ViewBuilder private func results(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    HStack {
      Picker(L10n.text("Zahlungsansicht"), selection: $view) {
        ForEach(Presentation.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 340)
      Spacer()
      if view == .chart || view == .matrix {
        Picker(L10n.text("Gruppierung"), selection: $grouping) {
          ForEach(PaymentGrouping.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
        }.frame(maxWidth: 170)
      }
    }
    switch view {
    case .chart: chartPanel(matrix, currency: report.currency)
    case .matrix: matrixPanel(matrix, currency: report.currency)
    case .calendar: calendarPanel(matrix, currency: report.currency)
    case .bookings:
      let rows = model.document.transactions.filter { matrix.transactionIds.contains($0.id) }
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(
            L10n.text("Zugehörige Buchungen"),
            L10n.text("%@ Originalbuchungen zur Auswertung", String(rows.count))
          )
          .padding([.horizontal, .top], 14)
          if rows.isEmpty {
            EmptyPanel(
              L10n.text("Keine zugehörigen Buchungen"),
              L10n.text("Für diese Zahlungen fehlen Buchungsreferenzen."))
          } else {
            BookingTable(rows: rows, document: model.document, edit: edit)
          }
        }
      }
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
          subtitle: L10n.text("Gesamt im Zeitraum · %@", total)
        ) {
          if grouping != .year { Toggle(L10n.text("Je Jahr kumuliert"), isOn: $cumulative) }
        }
        PaymentsChart(
          matrix: matrix, grouping: grouping, currency: currency,
          cumulative: cumulative && grouping != .year)
      }.padding(14)
    }
  }

  private func matrixPanel(_ matrix: PaymentMatrix, currency: String) -> some View {
    let pageSize = 6
    let maxPage = max(0, (matrix.periods.count - 1) / pageSize)
    let page = min(previousPage, maxPage)
    let end = max(0, matrix.periods.count - page * pageSize)
    let start = max(0, end - pageSize)
    let periods = Array(matrix.periods[start..<end])
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Zahlungsmatrix"),
          subtitle: matrix.hasHiddenRows
            ? L10n.text(
              "%@ sichtbare Anlagen · Summe enthält auch ausgeblendete Anlagen",
              String(matrix.rows.count))
            : L10n.text(
              "%@ Anlagen · Summe umfasst den gesamten Berichtszeitraum",
              String(matrix.rows.count))
        ) {
          Button {
            export(matrix, currency: currency)
          } label: {
            Label(L10n.text("Matrix als CSV …"), systemImage: "square.and.arrow.up")
          }
        }
        HStack {
          Toggle(L10n.text("Inaktive Anlagen zusammenfassen"), isOn: $consolidateRetired)
          Spacer(minLength: 0)
          if maxPage > 0 {
            Button {
              previousPage = min(page + 1, maxPage)
            } label: {
              Label(L10n.text("Frühere Zeiträume"), systemImage: "chevron.left")
            }.labelStyle(.iconOnly).disabled(page >= maxPage).help(L10n.text("Frühere Zeiträume"))
            Text("\(maxPage - page + 1) / \(maxPage + 1)").monospacedDigit()
              .accessibilityLabel(
                L10n.text(
                  "Seite %@ von %@", String(describing: maxPage - page + 1),
                  String(describing: maxPage + 1)))
            Button {
              previousPage = max(page - 1, 0)
            } label: {
              Label(L10n.text("Spätere Zeiträume"), systemImage: "chevron.right")
            }.labelStyle(.iconOnly).disabled(page == 0).help(L10n.text("Spätere Zeiträume"))
          }
        }
        ScrollView(.horizontal) {
          LazyVStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
              Text(L10n.text("Anlage")).frame(width: 155, alignment: .leading)
              ForEach(periods) { Text($0.label).frame(width: 89, alignment: .trailing) }
              Text(L10n.text("Summe")).frame(width: 100, alignment: .trailing)
            }.font(.caption.weight(.semibold)).padding(.vertical, 6)
              .accessibilityAddTraits(.isHeader)
            Divider()
            matrixRow(
              L10n.text("Gesamt"), cells: matrix.totals, total: matrix.total, periods: periods,
              currency: currency
            ).fontWeight(.semibold)
            ForEach(matrix.rows) { row in
              Divider()
              matrixRow(
                row.displayName, cells: row.cells, total: row.total, periods: periods,
                currency: currency, vehicle: row.id)
            }
          }.fixedSize(horizontal: true, vertical: false)
        }
      }.padding(14)
    }
  }

  private func matrixRow(
    _ name: String, cells: [String: PaymentCell], total: PaymentCell, periods: [PaymentPeriod],
    currency: String, vehicle: PaymentMatrix.Vehicle? = nil
  ) -> some View {
    HStack(spacing: 8) {
      Group {
        if case .asset(let id) = vehicle, model.document.securities.contains(where: { $0.id == id })
        {
          Button(name) { onSecurity(id) }.buttonStyle(.link)
        } else {
          Text(name)
        }
      }.lineLimit(1).help(name).frame(width: 155, alignment: .leading)
      ForEach(periods) { period in
        let cell = (cells[period.id] ?? .zero).formatted(currency)
        FinancialValue(cell).frame(width: 89, alignment: .trailing)
          .accessibilityLabel(
            hidesFinancialValues
              ? L10n.text("%@, Wert ausgeblendet", period.label)
              : "\(period.label), \(cell)"
          )
      }
      FinancialValue(total.formatted(currency)).frame(width: 100, alignment: .trailing)
        .accessibilityLabel(
          hidesFinancialValues
            ? L10n.text("Summe ausgeblendet")
            : L10n.text("Summe %@", String(describing: total.formatted(currency))))
    }.font(.caption).monospacedDigit().padding(.vertical, 7)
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
          title: L10n.text("Zahlungskalender"),
          subtitle: L10n.text("Monatssummen im ausgewählten Bericht")
        ) {
          Picker(
            L10n.text("Kalenderjahr"), selection: Binding(get: { year }, set: { selectedYear = $0 })
          ) {
            ForEach(years, id: \.self) { Text(String($0)).tag($0) }
          }.frame(maxWidth: 175)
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
      details.append(L10n.text("%@ weitere Anlagen", String(rows.count - 5)))
    }
    if matrix.hasHiddenRows {
      details.append(L10n.text("Die Summe kann Zahlungen ausgeblendeter Anlagen enthalten."))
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
      model.status = L10n.text("Zahlungsmatrix exportiert")
    } catch { model.error = error.localizedDescription }
  }
}

extension PaymentMode {
  fileprivate var title: String {
    switch self {
    case .dividends: L10n.text("Dividenden")
    case .interest: L10n.text("Zinsen")
    case .earnings: L10n.text("Erträge")
    case .taxes: L10n.text("Steuern")
    case .fees: L10n.text("Gebühren")
    case .saving: L10n.text("Sparen")
    case .trades: L10n.text("Handelsergebnis")
    case .all: L10n.text("Summe")
    }
  }
  fileprivate var usesGross: Bool { [.dividends, .interest, .earnings].contains(self) }
}
