import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneOverview: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var showsReturn = false
  private let chartHeight: CGFloat = 218

  var body: some View {
    let overview = previewsReportLoading ? nil : model.homeOverview
    let isLoading = previewsReportLoading || (model.reporting && overview == nil)
    let currency = overview?.baseCurrency ?? model.document.baseCurrency
    hero(overview, isLoading: isLoading).phoneTourTarget(.overview)
    if isLoading || overview != nil {
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Securities"),
          value: WorkbenchFormat.money(overview?.securitiesValue, currency),
          isLoading: isLoading),
        second: PhoneMetric(title: L10n.text("Cash"),
          value: WorkbenchFormat.money(overview?.cashValue, currency),
          isLoading: isLoading))
      PhoneCard {
        VStack(alignment: .leading, spacing: 4) {
          PhoneMetric(title: L10n.text("Capital Gain"),
            value: WorkbenchFormat.money(overview?.gain, currency), isLoading: isLoading)
          LoadingValueLabel(isLoading: isLoading, width: 110, height: 8) {
            if let percent = overview?.gainPercent {
              FinancialValue(L10n.text("%@ vs. cost basis", WorkbenchFormat.percent(percent, signed: true)))
            } else {
              Text(L10n.text("Market value minus cost basis"))
            }
          }.font(.footnote).foregroundStyle(.secondary)
        }.padding(13).accessibilityIdentifier("phone.overview.capital-gain")
      }
    }
    if let overview {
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
          PhoneHoldingRows(rows: Array(holdings.prefix(6)), entirePortfolio: true, push: push)
          PhoneAction(title: L10n.text("All holdings"), symbol: "list.bullet", prominent: false) {
            push(.overviewHoldings)
          }.accessibilityIdentifier("phone.overview.holdings")
        }
      }
      assetMix(overview)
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
    } else if isLoading {
      PhoneSection(L10n.text("Holdings", key: "report.balances")) {
        PhoneCard { PhoneLoadingRows(count: 6, rowHeight: 58) }
          .accessibilityRepresentation { Text(L10n.text("Calculating…")) }
      }
      assetMix(nil)
    }
  }

  private func assetMix(_ overview: Overview?) -> some View {
    PhoneSection(L10n.text("Asset Mix")) {
      PhoneCard {
        if let overview {
          OverviewAssetMixChart(overview: overview).padding(13)
          PhoneRow(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency))
          PhoneRow(title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency))
        } else {
          LoadingChartRing(height: 114).padding(13)
            .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
          PhoneLoadingRows(count: 2)
        }
        PhoneAction(title: L10n.text("Open Allocation"), symbol: "arrow.right", prominent: false) {
          push(.section(.allocation))
        }.padding(13)
      }
    }
  }

  private var chartMetric: some View {
    PhoneSegmentedControl(title: L10n.text("Chart Metric"), options: [false, true],
      selection: $showsReturn, compact: true) {
      L10n.text($0 ? "Return" : "Portfolio Value")
    }
  }

  private var chartSettings: some View {
    PhoneReportPeriodControl(appearance: .compactGlass, openReportSettings: { push(.overviewReportSettings) })
      .accessibilityIdentifier("phone.overview.period")
  }

  private func hero(_ overview: Overview?, isLoading: Bool) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 4) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 6) {
            chartMetric.fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            chartSettings.fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: 4) {
            chartMetric
            chartSettings
          }
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(showsReturn ? L10n.text("Time-Weighted Rate of Return") : L10n.text("Total Assets"))
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
          LoadingValueLabel(isLoading: isLoading, width: 128, height: 18) {
            Group {
              if showsReturn {
                Text(WorkbenchFormat.percent(overview?.twr, signed: true))
              } else {
                FinancialValue(WorkbenchFormat.money(overview?.totalValue, overview?.baseCurrency ?? model.document.baseCurrency))
              }
            }
            .font(.largeTitle.weight(.semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let overview {
          WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: showsReturn,
            valueLabel: L10n.text("Total Assets"), chartHeight: chartHeight, allowsTouchScrubbing: true,
            showsInspectionHint: false)
        } else if isLoading {
          ChartLoadingPlaceholder(height: chartHeight, showsDetails: false, legendItems: showsReturn ? 0 : 2)
        } else {
          PhoneReportState(entirePortfolio: true)
        }
      }.padding(.horizontal, 14).padding(.vertical, 10)
    }
  }
}

struct PhoneReportPeriodControl: View {
  enum Appearance {
    case chart, glass, compactGlass, setting
  }

  @EnvironmentObject private var model: PhoneModel
  var fillsWidth = false
  var appearance = Appearance.chart
  var openReportSettings: (() -> Void)? = nil

  var body: some View {
    ChartPeriodControl(
      period: $model.period, dates: min(model.customStartDate, model.valuationDate)...model.valuationDate,
      applyDates: { dates in
        model.valuationDate = dates.upperBound
        model.customStartDate = dates.lowerBound
      }, openReportSettings: openReportSettings
    ) { period in
      switch appearance {
      case .chart:
        ChartControlLabel(period.shortTitle, symbol: "calendar", menu: true, fillsWidth: fillsWidth)
      case .glass:
        PhoneCompactLabel(title: period.title, symbol: "calendar", compact: true)
      case .compactGlass:
        PhoneCompactLabel(title: period.shortTitle, symbol: "calendar", compact: true, menuChevron: true,
          fillsWidth: fillsWidth, glassCornerRadius: fillsWidth ? 14 : nil)
      case .setting:
        PhoneChoiceLabel(title: period.title)
      }
    }
  }
}

struct PhoneReportSettingsSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    VStack(spacing: 4) {
      PhoneSheetHeader(title: L10n.text("Report settings"), actionTitle: L10n.text("Done")) { dismiss() }
      ScrollView {
        VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
          PhoneReportSettings()
        }
        .padding(.horizontal, 16).padding(.vertical, PhoneControlMetrics.pageVerticalInset)
      }
    }
    .background(PhoneTheme.canvas(scheme))
    #if os(iOS)
    .presentationDragIndicator(.visible)
    #endif
  }
}

struct PhoneReportSettings: View {
  @EnvironmentObject private var model: PhoneModel
  var showsScope = true
  var showsPrivacyPolicy = false
  var body: some View {
    PhoneSection(L10n.text("Reporting period")) {
      PhoneCard {
        PhoneReportSettingRow(title: L10n.text("Period")) {
          PhoneReportPeriodControl(appearance: .setting)
            .accessibilityIdentifier("phone.report.period")
        }
        Divider().padding(.horizontal, 14)
        PhoneReportSettingRow(title: L10n.text("Valuation date")) {
          DatePicker(L10n.text("Valuation date"), selection: $model.valuationDate, displayedComponents: .date)
            .labelsHidden()
            #if os(iOS)
            .datePickerStyle(.compact)
            #endif
            .accessibilityLabel(L10n.text("Valuation date"))
        }
      }
    }
    if showsScope {
      PhoneSection(L10n.text("Report scope")) {
        PhoneCard {
          PhoneReportSettingRow(title: L10n.text("Portfolio")) {
            PhoneReportScopeMenu(document: model.document, selection: $model.reportScopeSelection,
              appearance: .setting)
              .accessibilityIdentifier("phone.report.scope")
          }
          Divider().padding(.horizontal, 14)
          costBasis
          if showsPrivacyPolicy {
            Divider().padding(.horizontal, 14)
            PhonePrivacyPolicyLink()
          }
        }
      }
    } else {
      PhoneCard { costBasis }
    }
    PhoneAction(title: L10n.text("Recalculate"), symbol: "arrow.clockwise") {
      model.refresh()
    }.disabled(model.reporting).accessibilityIdentifier("phone.report.recalculate")
  }

  private var costBasis: some View {
    let title = L10n.text("Cost basis")
    let value = model.costMethod == "movingAverage" ? L10n.text("Moving average") : "FIFO"
    return PhoneReportSettingRow(title: title) {
      Menu {
        Picker(title, selection: $model.costMethod) {
          Text("FIFO").tag("fifo")
          Text(L10n.text("Moving average")).tag("movingAverage")
        }.pickerStyle(.inline)
      } label: {
        PhoneChoiceLabel(title: value)
      }
      .accessibilityLabel(title)
      .accessibilityValue(value)
      .accessibilityIdentifier("phone.report.cost-basis")
    }
  }
}

private struct PhoneReportSettingRow<Control: View>: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  @ViewBuilder let control: () -> Control

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        stacked
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            caption.fixedSize()
            Spacer(minLength: 0)
            control().fixedSize(horizontal: true, vertical: false)
          }
          stacked
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .phoneControlRow(inset: 14)
  }

  private var caption: some View {
    Text(title).accessibilityHidden(true)
  }

  private var stacked: some View {
    VStack(alignment: .leading, spacing: 2) {
      caption
      control()
    }.padding(.vertical, 4)
  }
}

struct PhonePerformance: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selection: String
  let push: (PhoneRoute) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        PhonePanelHeading(title: L10n.text("Return over time"), subtitle: model.activeReportScopeTitle)
        PhoneChartReportSettingsButton { push(.reportSettings) }
          .accessibilityIdentifier("phone.analysis.settings")
      }
      PhoneCard {
        PhonePerformanceProfile(selection: $selection, overview: model.overview,
          openProfiles: { push(.chartProfiles(.performance)) })
          .padding(12)
      }
    }
    if model.overview != nil || model.reporting {
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Time-weighted return"),
          value: WorkbenchFormat.percent(model.overview?.twr, signed: true), isLoading: model.overview == nil),
        second: PhoneMetric(title: L10n.text("IRR"),
          value: WorkbenchFormat.percent(model.overview?.irr, signed: true), isLoading: model.overview == nil))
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
