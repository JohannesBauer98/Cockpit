import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct OverviewPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  package let onSecurity: (String) -> Void
  package let onImport: () -> Void
  package let onFirstBooking: () -> Void
  package let onAddPortfolio: () -> Void
  package let onAllPositions: () -> Void
  package let onAllocation: () -> Void

  package var body: some View {
    let overview = model.overview
    let currency = overview?.baseCurrency ?? model.document.baseCurrency
    let firstAction = FirstBookingAction(model.document)
    PageTitle(L10n.text("Overview"), L10n.text("Assets, holdings and performance."))
    if let firstAction {
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(title: L10n.text("Portfolio Value Over Time"), subtitle: nil) {
            PeriodPicker(model: model)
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
              if model.document.portfolios.isEmpty {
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
      OverviewHistoryPanel(model: model, overview: overview, currency: currency)
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 132), spacing: 12), count: 3),
        spacing: 12
      ) {
        MetricCard(
          title: L10n.text("Securities"),
          value: WorkbenchFormat.money(overview?.securitiesValue, currency),
          detail: L10n.text("Market Value of Holdings"), symbol: "chart.xyaxis.line")
        MetricCard(
          title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview?.cashValue, currency),
          detail: L10n.text("Account Balance", key: "dashboard.accountBalance"),
          symbol: "wallet.bifold")
        MetricCard(
          title: L10n.text("Capital Gain"), value: WorkbenchFormat.money(overview?.gain, currency),
          detail: overview?.gainPercent == nil
            ? L10n.text("Market value minus cost basis")
            : L10n.text(
              "%@ vs. cost basis",
              String(describing: WorkbenchFormat.percent(overview?.gainPercent, signed: true))),
          symbol: "chart.line.uptrend.xyaxis",
          detailColor: WorkbenchFormat.percentColor(overview?.gainPercent))
      }
      if let overview {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: WorkbenchStyle.pageSpacing) {
            positions(overview.holdings).frame(minWidth: 525)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
              .frame(minWidth: 240, idealWidth: 270, maxWidth: 320)
          }
          VStack(spacing: WorkbenchStyle.pageSpacing) {
            positions(overview.holdings)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
          }
        }
      } else {
        positions([])
      }
    }
    DataWarnings(title: L10n.text("Import notes"), messages: model.document.warnings)
  }

  private func positions(_ holdings: [Holding]) -> some View {
    let visible = visibility.visibleHoldings(holdings, in: model.document)
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Holdings"),
          subtitle: L10n.text("%@ open holdings as of the valuation date", String(visible.count))
        ) {
          Button(L10n.text("All securities"), action: onAllPositions)
        }.padding([.horizontal, .top], WorkbenchStyle.panelInset)
        HoldingsTable(
          holdings: holdings, document: model.document, onSecurity: onSecurity)
      }
    }
  }

  package init(
    model: FeatureModel, onSecurity: @escaping (String) -> Void, onImport: @escaping () -> Void,
    onFirstBooking: @escaping () -> Void, onAddPortfolio: @escaping () -> Void,
    onAllPositions: @escaping () -> Void, onAllocation: @escaping () -> Void
  ) {
    self.model = model
    self.onSecurity = onSecurity
    self.onImport = onImport
    self.onFirstBooking = onFirstBooking
    self.onAddPortfolio = onAddPortfolio
    self.onAllPositions = onAllPositions
    self.onAllocation = onAllocation
  }
}

package struct OverviewHistoryPanel: View {
  @ObservedObject package var model: FeatureModel
  package let overview: Overview?
  package let currency: String
  @State private var showsReturn = false

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 13) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 20) {
            headline
            Spacer(minLength: 8)
            chartControls
          }
          VStack(alignment: .leading, spacing: 12) {
            headline
            chartControls
          }
        }
        Divider()
        if model.busy && overview == nil {
          ProgressView(L10n.text("Calculating Asset Performance"))
            .frame(maxWidth: .infinity, minHeight: 200)
        } else {
          WealthChart(
            points: overview?.timeline ?? [], currency: currency, returnSeries: showsReturn,
            valueLabel: L10n.text("Total Assets"),
            chartLabel: L10n.text("Portfolio Value Over Time"),
            chartHeight: 200)
        }
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }

  private var headline: some View {
    HStack(alignment: .top, spacing: 24) {
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Total Assets")).font(.subheadline).foregroundStyle(.secondary)
        FinancialValue(WorkbenchFormat.money(overview?.totalValue, currency))
          .font(.system(size: 32, weight: .semibold)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.65)
        Text(L10n.text("As of %@ · %@",
          WorkbenchFormat.dayLabel(overview?.date ?? WorkbenchFormat.iso(model.valuationDate)), currency))
          .font(.caption).foregroundStyle(.secondary)
      }.accessibilityElement(children: .combine)
      Divider().frame(height: 64)
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Time-Weighted Rate of Return")).font(.subheadline).foregroundStyle(.secondary)
        Text(WorkbenchFormat.percent(overview?.twr, signed: true))
          .font(.system(size: 32, weight: .semibold)).monospacedDigit()
          .foregroundStyle(WorkbenchFormat.percentColor(overview?.twr))
        Text(L10n.text("%@ · time-weighted (TTWROR)", model.period.title))
          .font(.caption).foregroundStyle(.secondary)
      }.accessibilityElement(children: .combine)
    }
  }

  private var chartControls: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        OverviewChartMetricPicker(showsReturn: $showsReturn).fixedSize()
        PeriodPicker(model: model)
      }
      VStack(alignment: .leading, spacing: 8) {
        OverviewChartMetricPicker(showsReturn: $showsReturn)
        PeriodPicker(model: model)
      }
    }
  }

  package init(model: FeatureModel, overview: Overview? = nil, currency: String) {
    self.model = model
    self.overview = overview
    self.currency = currency
  }
}

package struct OverviewAssetMix: View {
  package let overview: Overview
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
        label: L10n.text("Securities"), value: overview.securitiesValue,
        color: WorkbenchChartStyle.primary),
      Slice(
        label: L10n.text("Accounts"), value: overview.cashValue, color: WorkbenchChartStyle.muted),
    ]
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(L10n.text("Asset Mix"), L10n.text("Securities and account balances"))
        OverviewAssetMixChart(overview: overview)
        VStack(spacing: 8) {
          ForEach(slices) { slice in
            HStack {
              Circle().fill(slice.color).frame(width: 8, height: 8).accessibilityHidden(true)
              Text(slice.label)
              Spacer(minLength: 4)
              FinancialValue(WorkbenchFormat.money(slice.value, overview.baseCurrency))
                .monospacedDigit().fontWeight(.medium)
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

  package init(overview: Overview, onAllocation: @escaping () -> Void) {
    self.overview = overview
    self.onAllocation = onAllocation
  }
}
