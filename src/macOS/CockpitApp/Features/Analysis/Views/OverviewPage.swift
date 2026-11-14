import AnalysisState
import AppContracts
import DesignSystem
import DesktopPortfolioControls
import Foundation
import PortfolioCore
import SwiftUI

package struct OverviewPage<Document: ObservableObject & DocumentReading>: View {
  @ObservedObject private var reading: Document
  @ObservedObject private var settings: ReportSettings
  @ObservedObject private var calculator: OverviewCalculator
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  package let onSecurity: (String) -> Void
  package let onImport: () -> Void
  package let onFirstBooking: () -> Void
  package let onAddPortfolio: () -> Void
  package let onAllPositions: () -> Void
  package let onAllocation: () -> Void

  package var body: some View {
    let document = reading.document
    // AppShell refreshes this result in client scope when Overview is active.
    let overview = previewsReportLoading ? nil : calculator.overview
    let isLoading = previewsReportLoading || (calculator.busy && overview == nil)
    let currency = overview?.baseCurrency ?? document.baseCurrency
    let firstAction = FirstBookingAction(document)
    PageTitle(L10n.text("Overview"), L10n.text("Assets, holdings and performance."))
    if let firstAction {
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(title: L10n.text("Portfolio Value Over Time"), subtitle: nil) {
            PeriodPicker(settings: settings)
          }
          EmptyPanel(
            title: L10n.text("Your First Portfolio Overview"),
            message: firstAction == .addAccount
              ? L10n.text("Import existing data or create an account for your transactions.")
              : L10n.text("Import existing data or record your first deposit."),
            symbol: "chart.line.uptrend.xyaxis"
          ) {
            HStack(spacing: 8) {
              Button(action: onImport) {
                Label(L10n.text("Import data"), systemImage: "square.and.arrow.down")
              }
              .buttonStyle(.borderedProminent)
              Button(action: onFirstBooking) {
                Label(
                  firstAction == .addAccount
                    ? L10n.text("Create account") : L10n.text("Record Deposit"),
                  systemImage: firstAction == .addAccount ? "building.columns" : "plus")
              }
              if document.portfolios.isEmpty {
                Button(L10n.text("Create Portfolio"), action: onAddPortfolio)
              }
            }
          }
          .padding(.vertical, 18)
        }
        .padding(WorkbenchStyle.panelInset)
      }
      positions(overview?.holdings ?? [])
    } else {
      OverviewHistoryPanel(settings: settings, overview: overview, currency: currency, isLoading: isLoading)
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 132), spacing: 12), count: 3),
        spacing: 12
      ) {
        MetricCard(
          title: L10n.text("Securities"),
          value: WorkbenchFormat.money(overview?.securitiesValue, currency),
          detail: L10n.text("Market Value of Holdings"), symbol: "chart.xyaxis.line",
          isLoading: isLoading)
        MetricCard(
          title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview?.cashValue, currency),
          detail: L10n.text("Account Balance", key: "dashboard.accountBalance"),
          symbol: "wallet.bifold", isLoading: isLoading)
        MetricCard(
          title: L10n.text("Capital Gain"), value: WorkbenchFormat.money(overview?.gain, currency),
          detail: overview?.gainPercent == nil
            ? L10n.text("Market value minus cost basis")
            : L10n.text(
              "%@ vs. cost basis",
              String(describing: WorkbenchFormat.percent(overview?.gainPercent, signed: true))),
          symbol: "chart.line.uptrend.xyaxis",
          detailColor: WorkbenchFormat.percentColor(overview?.gainPercent), isLoading: isLoading)
      }
      if overview != nil || isLoading {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: WorkbenchStyle.pageSpacing) {
            positions(overview?.holdings ?? [], isLoading: isLoading).frame(minWidth: 525)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
              .frame(minWidth: 240, idealWidth: 270, maxWidth: 320)
          }
          VStack(spacing: WorkbenchStyle.pageSpacing) {
            positions(overview?.holdings ?? [], isLoading: isLoading)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
          }
        }
      } else {
        positions([])
      }
    }
    DataWarnings(title: L10n.text("Import notes"), messages: document.warnings)
  }

  private func positions(_ holdings: [Holding], isLoading: Bool = false) -> some View {
    let document = reading.document
    let visible = visibility.visibleHoldings(holdings, in: document)
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Holdings"),
          subtitle: isLoading ? nil
            : L10n.text("%@ open holdings as of the valuation date", String(visible.count))
        ) {
          Button(L10n.text("All securities"), action: onAllPositions)
        }.padding([.horizontal, .top], WorkbenchStyle.panelInset)
        if isLoading {
          ReportTableLoading(titles: [
            L10n.text("Security"), L10n.text("Shares"), L10n.text("Quote"),
            L10n.text("Market Value"), L10n.text("Capital Gain"),
          ], rowCount: 8, rowHeight: 37, maxHeight: 310)
        } else {
          HoldingsTable(
            holdings: holdings, document: document, onSecurity: onSecurity)
        }
      }
    }
  }

  package init(
    document: Document, settings: ReportSettings, calculator: OverviewCalculator,
    onSecurity: @escaping (String) -> Void, onImport: @escaping () -> Void,
    onFirstBooking: @escaping () -> Void, onAddPortfolio: @escaping () -> Void,
    onAllPositions: @escaping () -> Void, onAllocation: @escaping () -> Void
  ) {
    reading = document
    self.settings = settings
    self.calculator = calculator
    self.onSecurity = onSecurity
    self.onImport = onImport
    self.onFirstBooking = onFirstBooking
    self.onAddPortfolio = onAddPortfolio
    self.onAllPositions = onAllPositions
    self.onAllocation = onAllocation
  }
}

private struct OverviewHistoryPanel: View {
  @ObservedObject private var settings: ReportSettings
  private let overview: Overview?
  private let currency: String
  private let isLoading: Bool
  @State private var showsReturn = false
  private let chartHeight: CGFloat = 200

  init(settings: ReportSettings, overview: Overview?, currency: String, isLoading: Bool) {
    self.settings = settings
    self.overview = overview
    self.currency = currency
    self.isLoading = isLoading
  }

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 13) {
        ChartPanelHeader {
          headline
        } controls: {
          chartControls
        }
        Divider()
        if isLoading {
          ChartLoadingPlaceholder(height: chartHeight, legendItems: showsReturn ? 0 : 2)
        } else {
          WealthChart(
            points: overview?.timeline ?? [], currency: currency, returnSeries: showsReturn,
            valueLabel: L10n.text("Total Assets"),
            chartLabel: L10n.text("Portfolio Value Over Time"),
            chartHeight: chartHeight)
        }
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }

  private var headline: some View {
    HStack(alignment: .top, spacing: 24) {
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Total Assets")).font(.subheadline).foregroundStyle(.secondary)
        LoadingValueLabel(isLoading: isLoading, width: 126, height: 20) {
          FinancialValue(WorkbenchFormat.money(overview?.totalValue, currency))
            .font(.system(size: 32, weight: .semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65)
        }
        Text(L10n.text("As of %@ · %@",
          WorkbenchFormat.dayLabel(overview?.date ?? WorkbenchFormat.iso(settings.valuationDate)), currency))
          .font(.caption).foregroundStyle(.secondary)
      }.accessibilityElement(children: .combine)
      Divider().frame(height: 64)
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Time-Weighted Rate of Return")).font(.subheadline).foregroundStyle(.secondary)
        LoadingValueLabel(isLoading: isLoading, width: 92, height: 20) {
          Text(WorkbenchFormat.percent(overview?.twr, signed: true))
            .font(.system(size: 32, weight: .semibold)).monospacedDigit()
            .foregroundStyle(WorkbenchFormat.percentColor(overview?.twr))
        }
        Text(L10n.text("%@ · time-weighted (TTWROR)", settings.period.title))
          .font(.caption).foregroundStyle(.secondary)
      }.accessibilityElement(children: .combine)
    }
  }

  private var chartControls: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        OverviewChartMetricPicker(showsReturn: $showsReturn).fixedSize()
        PeriodPicker(settings: settings)
      }
      VStack(alignment: .leading, spacing: 8) {
        OverviewChartMetricPicker(showsReturn: $showsReturn)
        PeriodPicker(settings: settings)
      }
    }
  }
}

package struct OverviewAssetMix: View {
  package let overview: Overview?
  package let onAllocation: () -> Void

  private struct Slice: Identifiable {
    let label: String
    let value: String?
    let color: Color
    var id: String { label }
  }

  package var body: some View {
    let slices = [
      Slice(
        label: L10n.text("Securities"), value: overview?.securitiesValue,
        color: WorkbenchChartStyle.primary),
      Slice(
        label: L10n.text("Accounts"), value: overview?.cashValue, color: WorkbenchChartStyle.muted),
    ]
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(L10n.text("Asset Mix"), L10n.text("Securities and account balances"))
        if let overview {
          OverviewAssetMixChart(overview: overview)
        } else {
          LoadingChartRing(height: 114)
            .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
        }
        VStack(spacing: 8) {
          ForEach(slices) { slice in
            HStack {
              Circle().fill(slice.color).frame(width: 8, height: 8).accessibilityHidden(true)
              Text(slice.label)
              Spacer(minLength: 4)
              if let overview {
                FinancialValue(WorkbenchFormat.money(slice.value, overview.baseCurrency))
                  .monospacedDigit().fontWeight(.medium)
              } else {
                LoadingBar(width: 64)
              }
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
          }
        }
        Divider()
        Button(action: onAllocation) {
          Label(L10n.text("Open Allocation"), systemImage: "arrow.right")
        }.buttonStyle(.link)
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }

  package init(overview: Overview?, onAllocation: @escaping () -> Void) {
    self.overview = overview
    self.onAllocation = onAllocation
  }
}
