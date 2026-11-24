import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

enum PhonePerformanceBreakdownPage: String, CaseIterable, Identifiable, Hashable, Sendable {
  case contributions, income, securities

  var id: Self { self }
  var title: String {
    switch self {
    case .contributions: L10n.text("Performance Contributions")
    case .income: L10n.text("Income Transactions")
    case .securities: L10n.text("Security Performance")
    }
  }
  var icon: String {
    switch self {
    case .contributions: "chart.bar"
    case .income: "banknote"
    case .securities: "chart.line.uptrend.xyaxis"
    }
  }
}

struct PhonePerformanceBreakdown: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var completed: Query?
  @State private var output: Output?
  @State private var error: String?
  @State private var search = ""
  let page: PhonePerformanceBreakdownPage
  let push: (PhoneRoute) -> Void

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let page: PhonePerformanceBreakdownPage
  }

  private enum Output: Sendable {
    case contributions(PerformanceAttribution)
    case income([PortfolioCore.Transaction])
    case securities([SecurityPerformance])

    static func calculate(_ page: PhonePerformanceBreakdownPage, request: ReportAnalysisRequest) throws -> Self {
      let context = try request.prepare()
      let options = reportOptionsWithStart(context)
      return switch page {
      case .contributions: .contributions(try calculateAttribution(context.document, options: options))
      case .income: .income(reportIncomeBookings(context).sorted { $0.date > $1.date })
      case .securities: .securities(try calculateSecurityPerformance(context.document, options: options))
      }
    }
  }

  var body: some View {
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options, page: page)
    VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      PhoneReportScopeControls { push(.reportSettings) }
      PhoneCard {
        PhoneReportPeriodControl().phoneControlRow()
      }
      if page == .securities {
        PhoneField(label: L10n.text("Search for a security"), value: $search)
      }
      if previewsReportLoading || completed != query {
        if page == .contributions {
          contributions(nil)
        } else {
          PhoneCard { PhoneLoadingRows(count: 6, rowHeight: 58, loadingLabel: L10n.text("Calculating Series")) }
        }
      } else if let error {
        PhoneMessages(title: L10n.text("Could Not Calculate Metrics"), messages: [error], symbol: "exclamationmark.triangle")
      } else if let output {
        switch output {
        case .contributions(let value): contributions(value)
        case .income(let rows): income(rows)
        case .securities(let rows): securities(rows)
        }
      }
    }
    .task(id: query) {
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let result = try await calculateReport { try Output.calculate(query.page, request: request) }
        guard !Task.isCancelled else { return }
        output = result
        error = nil
      } catch {
        guard !Task.isCancelled else { return }
        output = nil
        self.error = error.localizedDescription
      }
      completed = query
    }
  }

  @ViewBuilder private func contributions(_ value: PerformanceAttribution?) -> some View {
    let rows: [(String, String?)] = [
      ("Opening Value", value?.startValue), ("Closing Value", value?.endValue),
      ("Net External Inflows", value?.netExternalFlows), ("Gross Income", value?.earningsGross),
      ("Fees", value?.fees), ("Taxes", value?.taxes),
      ("Realised Capital Gains", value?.realizedGain), ("Unrealised Capital Gains", value?.unrealizedGain),
      ("Currency Effect", value?.currencyGain), ("Asset and Currency Effect", value?.investmentAndCurrencyChange),
    ]
    Text(L10n.text("Income, costs and market movements during the period"))
      .font(.subheadline).foregroundStyle(.secondary)
    PhoneCard {
      ForEach(rows, id: \.0) { title, amount in
        PhoneRow(title: L10n.text(title),
          value: WorkbenchFormat.money(amount, value?.currency ?? model.document.baseCurrency),
          isValueLoading: value == nil)
      }
    }
    if let value, !value.warnings.isEmpty {
      PhoneMessages(title: L10n.text("Notes"), messages: value.warnings, symbol: "exclamationmark.triangle")
    }
  }

  @ViewBuilder private func income(_ rows: [PortfolioCore.Transaction]) -> some View {
    if rows.isEmpty {
      PhoneEmpty(title: L10n.text("No Income in This Period"), symbol: "banknote",
        detail: L10n.text("Change the period or reporting scope."))
    } else {
      if case .group = model.reportScopeSelection {
        Text(L10n.text("Amounts reflect group weights. Editing opens the original transaction."))
          .font(.footnote).foregroundStyle(.secondary)
      }
      PhoneBookingRows(rows: rows, push: push)
    }
  }

  @ViewBuilder private func securities(_ items: [SecurityPerformance]) -> some View {
    let active = visibility.visibleSecurityIDs(in: model.document)
    let visible = items.filter { active.contains($0.securityId) }
    let filtered = visible.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
    let ordered = filtered.sorted { lhs, rhs in
      if !hidden {
        let left = WorkbenchFormat.decimal(lhs.endValue) ?? 0
        let right = WorkbenchFormat.decimal(rhs.endValue) ?? 0
        if left != right { return left > right }
      }
      return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
    if ordered.isEmpty {
      PhoneEmpty(title: L10n.text("No Security Performance"), symbol: "chart.line.uptrend.xyaxis",
        detail: L10n.text(visible.isEmpty && !items.isEmpty
          ? "Show inactive securities in Settings." : "No metrics are available for this selection."))
    } else {
      PhoneCard {
        ForEach(ordered, id: \.securityId) { item in
          DisclosureGroup {
            PhoneRow(title: L10n.text("Time-Wtd. Return"), value: WorkbenchFormat.percent(item.twr, signed: true))
            PhoneRow(title: L10n.text("IRR"), value: WorkbenchFormat.percent(item.irr, signed: true))
            PhoneRow(title: L10n.text("Dividends"), value: WorkbenchFormat.money(item.dividends, item.currency))
            PhoneRow(title: L10n.text("Fees"), value: WorkbenchFormat.money(item.fees, item.currency))
            PhoneRow(title: L10n.text("Taxes"), value: WorkbenchFormat.money(item.taxes, item.currency))
            Button { push(.security(item.securityId)) } label: {
              PhoneRow(title: L10n.text("Security Details"), symbol: page.icon, next: true)
            }.buttonStyle(.plain)
          } label: {
            PhoneRow(title: item.name, value: WorkbenchFormat.money(item.endValue, item.currency))
          }.padding(.horizontal, 10)
        }
      }
    }
    let warnings = visible.flatMap { item in item.warnings.map { "\(item.name): \($0)" } }
    if !warnings.isEmpty {
      PhoneMessages(title: L10n.text("Security Performance Notes"), messages: warnings,
        symbol: "exclamationmark.triangle")
    }
  }
}
