import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct ReportScopePicker: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility

  package var body: some View {
    let document = model.document
    let labels = BookingImportLabels(document)
    let portfolios = visibility.portfolios(in: document)
    let accounts = visibility.accounts(in: document)
    let hiddenSelection: Bool =
      switch model.reportScopeSelection {
      case .portfolio(let id): !portfolios.contains { $0.id == id }
      case .account(let id): !accounts.contains { $0.id == id }
      case .client, .group: false
      }
    if !document.accounts.isEmpty || !document.portfolios.isEmpty {
      Picker(
        L10n.text("Reporting Scope"),
        selection: Binding(
          get: { hiddenSelection ? .client : model.reportScopeSelection },
          set: { model.reportScopeSelection = $0 })
      ) {
        Text(L10n.text("Entire Portfolio")).tag(ReportScopeSelection.client)
        if let groups = document.portfolioGroups, !groups.isEmpty {
          Section(L10n.text("Account Groups")) {
            ForEach(groups) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
          }
        }
        if !portfolios.isEmpty {
          Section(L10n.text("Portfolios with Reference Accounts")) {
            ForEach(portfolios) {
              Text(
                L10n.text(
                  "Portfolio · %@",
                  String(describing: assetStatusLabel(labels.portfolio($0.id), retired: $0.retired))
                )
              )
              .tag(ReportScopeSelection.portfolio($0.id))
            }
          }
        }
        if !accounts.isEmpty {
          Section(L10n.text("Accounts")) {
            ForEach(accounts) {
              Text(
                L10n.text(
                  "Account · %@",
                  String(describing: assetStatusLabel(labels.account($0.id), retired: $0.retired))
                )
              )
              .tag(ReportScopeSelection.account($0.id))
            }
          }
        }
      }
      .frame(maxWidth: 280)
      .onChange(of: hiddenSelection, initial: true) { _, hidden in
        if hidden { model.reportScopeSelection = .client }
      }
    }
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package struct PeriodPicker: View {
  @ObservedObject package var model: FeatureModel

  package var body: some View {
    VStack(alignment: .trailing, spacing: 5) {
      Picker(L10n.text("Period"), selection: $model.period) {
        Text(L10n.text("1M")).tag(ReportPeriod.month)
        Text(L10n.text("3M")).tag(ReportPeriod.quarter)
        Text(L10n.text("YTD")).tag(ReportPeriod.yearToDate)
        Text(L10n.text("1Y")).tag(ReportPeriod.year)
        Text(ReportPeriod.all.title).tag(ReportPeriod.all)
        Text(L10n.text("Custom")).tag(ReportPeriod.custom)
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 333)
      if model.period == .custom {
        DatePicker(
          L10n.text("From"), selection: $model.customStartDate, in: ...model.valuationDate,
          displayedComponents: .date
        )
        .help(L10n.text("The first day of the custom reporting period"))
      }
    }
    .guidanceTarget("period")
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package func valuationWarnings(_ overview: Overview?) -> [String] {
  (overview?.warnings ?? [])
    + (overview?.holdings.flatMap { holding in holding.warnings.map { "\(holding.name): \($0)" } }
      ?? [])
}

package struct HoldingsTable: View {
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var sortOrder: [KeyPathComparator<Item>]?
  @State private var privateSortOrder: [KeyPathComparator<Item>]?
  package let holdings: [Holding]
  package let document: PortfolioDocument
  package let fillsAvailableHeight: Bool
  package let onSecurity: (String) -> Void

  private struct Item: Identifiable {
    let id: String
    let holding: Holding
    let ticker: String?
    let shares: Decimal?
    let price: Decimal?
    let value: Decimal?
  }

  private func rows(_ holdings: [Holding]) -> [Item] {
    let securities = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return holdings.map { holding in
      Item(
        id: "\(holding.securityId)/\(holding.portfolioId ?? "")", holding: holding,
        ticker: securities[holding.securityId]?.ticker,
        shares: WorkbenchFormat.decimal(holding.shares),
        price: WorkbenchFormat.decimal(holding.price),
        value: WorkbenchFormat.decimal(holding.value))
    }
  }

  package var body: some View {
    let visible = visibility.visibleHoldings(holdings, in: document)
    if visible.isEmpty {
      Group {
        if holdings.isEmpty {
          EmptyPanel(
            L10n.text("No Open Holdings"),
            L10n.text("Holdings appear after an import or a securities transaction."))
        } else {
          EmptyPanel(
            L10n.text("No visible positions"),
            L10n.text("Show inactive holdings under Settings → General."))
        }
      }
      .frame(maxHeight: fillsAvailableHeight ? .infinity : nil, alignment: .top)
    } else {
      let nameSort = KeyPathComparator(\Item.holding.name, comparator: .localizedStandard)
      let defaultSort =
        Set(visible.map(\.currency)).count == 1
        ? KeyPathComparator(\Item.value, order: .reverse)
        : nameSort
      let sorting = Binding(
        get: {
          guard hidesFinancialValues else { return sortOrder ?? [defaultSort] }
          return privateSortOrder ?? [nameSort]
        },
        set: { comparators in
          if hidesFinancialValues {
            let visibleComparators = comparators.filter { $0.keyPath != \Item.value }
            if !visibleComparators.isEmpty { privateSortOrder = visibleComparators }
          } else {
            sortOrder = comparators
          }
        })
      let sortedRows = rows(visible).sorted(using: sorting.wrappedValue + [nameSort])
      Table(sortedRows, sortOrder: sorting) {
        TableColumn(L10n.text("Security"), sortUsing: nameSort) { row in
          Button {
            onSecurity(row.holding.securityId)
          } label: {
            HStack {
              SymbolTile(name: row.holding.name, code: row.ticker)
              Text(row.holding.name).fontWeight(.medium).lineLimit(1)
            }
          }.buttonStyle(.plain)
        }.width(min: 170)
        TableColumn(L10n.text("Shares"), sortUsing: KeyPathComparator(\Item.shares)) { row in
          Text(WorkbenchFormat.number(row.holding.shares)).monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 61, ideal: 80)
        TableColumn(L10n.text("Quote"), sortUsing: KeyPathComparator(\Item.price)) { row in
          Text(WorkbenchFormat.money(row.holding.price, row.holding.currency)).monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 75, ideal: 95)
        TableColumn(L10n.text("Market Value"), sortUsing: KeyPathComparator(\Item.value)) { row in
          FinancialValue(
            WorkbenchFormat.money(row.holding.value, row.holding.currency)
          ).monospacedDigit()
            .fontWeight(.medium)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 90, ideal: 115)
        TableColumn(
          L10n.text("Capital Gain"), sortUsing: KeyPathComparator(\Item.holding.gainPercent)
        ) { row in
          Text(WorkbenchFormat.percent(row.holding.gainPercent, signed: true))
            .foregroundStyle(WorkbenchFormat.percentColor(row.holding.gainPercent))
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 92)
      }
      .tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(
        height: fillsAvailableHeight
          ? nil : tableHeight(visible.count, rowHeight: 37, maxHeight: 310)
      )
      .frame(
        minHeight: fillsAvailableHeight ? 120 : nil,
        maxHeight: fillsAvailableHeight ? .infinity : nil)
    }
  }

  package init(
    holdings: [Holding], document: PortfolioDocument, fillsAvailableHeight: Bool = false,
    onSecurity: @escaping (String) -> Void
  ) {
    self.holdings = holdings
    self.fillsAvailableHeight = fillsAvailableHeight
    self.document = document
    self.onSecurity = onSecurity
  }
}
