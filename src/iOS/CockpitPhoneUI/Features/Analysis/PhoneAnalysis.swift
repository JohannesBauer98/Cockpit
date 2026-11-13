import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneOverview: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var showsReturn = false

  var body: some View {
    hero(model.overview)
    if let overview = model.overview {
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      let visible = visibility.visibleHoldings(overview.holdings, in: model.document)
      let holdings = hidden ? visible.sorted(by: phoneHoldingNamePrecedes) : visible
      PhoneSection(L10n.text("Holdings", key: "report.balances")) {
        if holdings.isEmpty {
          PhoneEmpty(title: L10n.text(overview.holdings.isEmpty ? "No Open Holdings" : "No visible positions"),
            symbol: "chart.bar.xaxis",
            detail: overview.holdings.isEmpty ? L10n.text("Holdings appear after an import or a securities transaction.")
              : L10n.text("Show inactive securities in Settings."))
          if model.document.transactions.isEmpty {
            if model.document.accounts.contains(where: { $0.retired != true }) {
              PhoneAction(title: L10n.text("New transaction"), symbol: "plus", prominent: false) {
                push(.editBooking(nil))
              }
            } else {
              PhoneAction(title: L10n.text("Add account"), symbol: "plus", prominent: false) {
                push(.editEntity(.account, nil))
              }.accessibilityIdentifier("phone.overview.first-account")
            }
          }
        } else {
          PhoneHoldingRows(rows: Array(holdings.prefix(6)), push: push)
          PhoneAction(title: L10n.text("All holdings"), symbol: "list.bullet", prominent: false) {
            push(.holdings)
          }.accessibilityIdentifier("phone.overview.holdings")
        }
      }
      PhoneSection(L10n.text("Asset Mix")) {
        PhoneCard {
          OverviewAssetMixChart(overview: overview).padding(13)
          PhoneRow(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency))
          PhoneRow(title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency))
          PhoneAction(title: L10n.text("Open Allocation"), symbol: "arrow.right", prominent: false) {
            push(.section(.allocation))
          }.padding(13)
        }
      }
      PhoneAction(title: L10n.text("Import & Export"), symbol: "arrow.down.doc", prominent: false) {
        push(.section(.transfer))
      }
      let warnings = valuationWarnings(overview)
      if !warnings.isEmpty {
        PhoneMessages(title: L10n.text("Valuation Notes"), messages: warnings, symbol: "exclamationmark.triangle")
      }
      if !model.document.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Import notes"), messages: model.document.warnings, symbol: "exclamationmark.triangle")
      }
    }
  }

  private var periodButton: some View {
    PhoneReportPeriodControl()
      .accessibilityIdentifier("phone.overview.period")
  }

  private var reportSettings: some View {
    PhoneChartReportSettingsButton { push(.reportSettings) }
      .accessibilityIdentifier("phone.report.settings")
  }

  private func hero(_ overview: Overview?) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(showsReturn ? L10n.text("Time-Weighted Rate of Return") : L10n.text("Total Assets"))
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
          Group {
            if showsReturn {
              Text(WorkbenchFormat.percent(overview?.twr, signed: true))
            } else {
              FinancialValue(WorkbenchFormat.money(overview?.totalValue, overview?.baseCurrency ?? model.document.baseCurrency))
            }
          }
          .font(.largeTitle.weight(.semibold)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.7)
          if model.reportScopeSelection != .client {
            Text(model.reportScopeSelection.title(in: model.document))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) {
            OverviewChartMetricPicker(showsReturn: $showsReturn).fixedSize()
            Spacer(minLength: 0)
            periodButton
            reportSettings
          }
          VStack(alignment: .leading, spacing: 8) {
            OverviewChartMetricPicker(showsReturn: $showsReturn)
            PhoneControlGroup { periodButton; reportSettings }
          }
        }
        Divider()
        if let overview {
          WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: showsReturn,
            valueLabel: L10n.text("Total Assets"), chartHeight: 218, allowsTouchScrubbing: true)
        } else {
          PhoneReportState()
        }
      }.padding(14)
    }
  }
}

struct PhoneReportPeriodControl: View {
  @EnvironmentObject private var model: PhoneModel

  var body: some View {
    ChartPeriodControl(
      period: $model.period, dates: min(model.customStartDate, model.valuationDate)...model.valuationDate
    ) { dates in
      model.valuationDate = dates.upperBound
      model.customStartDate = dates.lowerBound
    }
  }
}

struct PhoneChartReportSettingsButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ChartControlLabel(L10n.text("Report settings"), symbol: "gearshape", iconOnly: true)
    }.buttonStyle(.plain)
      .accessibilityLabel(L10n.text("Report settings"))
  }
}

struct PhoneReportChartControls: View {
  let push: (PhoneRoute) -> Void

  var body: some View {
    PhoneControlGroup {
      PhoneReportPeriodControl()
      PhoneChartReportSettingsButton { push(.reportSettings) }
    }
  }
}

struct PhoneReportSettings: View {
  @EnvironmentObject private var model: PhoneModel
  var showsScope = true
  var body: some View {
    PhoneSection(L10n.text("Reporting period")) {
      PhoneCard {
        PhoneReportPeriodControl()
          .padding(13).accessibilityIdentifier("phone.report.period")
        Divider()
        DatePicker(L10n.text("Valuation date"), selection: $model.valuationDate, displayedComponents: .date)
          .padding(13)
      }
    }
    if showsScope {
      PhoneSection(L10n.text("Report scope")) {
        PhoneCard {
          Picker(L10n.text("Scope"), selection: $model.reportScopeSelection) {
            Text(L10n.text("Entire Portfolio")).tag(ReportScopeSelection.client)
            ForEach(model.document.accounts) { Text($0.name).tag(ReportScopeSelection.account($0.id)) }
            ForEach(model.document.portfolios) { Text($0.name).tag(ReportScopeSelection.portfolio($0.id)) }
            ForEach(model.document.portfolioGroups ?? []) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
          }.padding(13).accessibilityIdentifier("phone.report.scope")
          costBasis
        }
      }
      PhoneAction(title: L10n.text("Recalculate"), symbol: "arrow.clockwise", prominent: false) {
        model.refresh()
      }.disabled(model.reporting).accessibilityIdentifier("phone.report.recalculate")
    } else {
      PhoneCard { costBasis }
    }
  }

  private var costBasis: some View {
    Picker(L10n.text("Cost basis"), selection: $model.costMethod) {
      Text("FIFO").tag("fifo")
      Text(L10n.text("Moving average")).tag("movingAverage")
    }.padding(13)
  }
}

struct PhonePerformance: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selection: String
  let push: (PhoneRoute) -> Void
  var body: some View {
    PhoneSection(L10n.text("Return over time")) {
      PhoneCard {
        PhonePerformanceProfile(selection: $selection, overview: model.overview,
          openProfiles: { push(.chartProfiles(.performance)) },
          openSettings: { push(.reportSettings) }).padding(12)
      }
    }
    if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Time-weighted return"), value: WorkbenchFormat.percent(overview.twr, signed: true)),
        second: PhoneMetric(title: "IRR", value: WorkbenchFormat.percent(overview.irr, signed: true)))
        .accessibilityIdentifier("phone.performance.metrics")
    }
    PhoneCard {
      PhoneRowLink(title: L10n.text("Benchmark"), symbol: "chart.xyaxis.line") {
        push(.benchmark)
      }.accessibilityIdentifier("phone.performance.benchmark")
      Divider().padding(.leading, 54)
      PhoneRowLink(title: L10n.text("Risk and Return"), symbol: "chart.dots.scatter") {
        push(.riskReturn)
      }.accessibilityIdentifier("phone.performance.risk")
    }
    if let overview = model.overview {
      PhoneSection(L10n.text("Risk & Return")) {
        let risk = calculateRisk(overview.timeline)
        PhoneCard {
          PhoneRow(title: L10n.text("Volatility"), value: WorkbenchFormat.percent(risk.annualizedVolatilityPercent))
          PhoneRow(title: L10n.text("Max drawdown"), value: WorkbenchFormat.percent(risk.maxDrawdownPercent))
          PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(overview.gain, overview.baseCurrency))
        }
      }
      PhoneSection(L10n.text("Analysis")) {
        PhoneCard {
          ForEach(PhonePerformanceBreakdownPage.allCases) { page in
            Button { push(.performanceBreakdown(page)) } label: {
              PhoneRow(title: page.title, symbol: page.icon, next: true)
            }.buttonStyle(.plain).accessibilityIdentifier("phone.performance.\(page.rawValue)")
          }
        }
      }
    }
  }
}
