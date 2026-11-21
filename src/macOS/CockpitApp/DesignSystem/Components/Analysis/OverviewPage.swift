import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct ReportScopePicker: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @State private var presented = false

  package var body: some View {
    let document = model.document
    let portfolios = visibility.portfolios(in: document)
    let accounts = visibility.accounts(in: document)
    let selection = model.reportScopeSelection
    let hiddenSelection: Bool = switch selection {
    case .portfolio(let id): !portfolios.contains { $0.id == id }
    case .account(let id): !accounts.contains { $0.id == id }
    case .client, .group: false
    }
    if !document.accounts.isEmpty || !document.portfolios.isEmpty || document.portfolioGroups?.isEmpty == false {
      let effective = hiddenSelection ? ReportScopeSelection.client : selection
      let choices = ReportScopeMenu.choices(document: document, accounts: accounts, portfolios: portfolios)
      let selected = choices.first { $0.id == effective } ?? choices[0]
      Button { presented = true } label: {
        SelectionFieldLabel(title: selected.title, symbol: selected.symbol, active: effective != .client)
      }
      .buttonStyle(.plain)
      .frame(minWidth: 165, idealWidth: 220, maxWidth: 250)
      .help(selected.title)
      .accessibilityLabel(L10n.text("Reporting Scope"))
      .accessibilityValue(selected.title + ", " + selected.detail)
      .popover(isPresented: $presented, arrowEdge: .bottom) {
        ReportScopeMenu(document: document, scope: $model.reportScopeSelection) { presented = false }
      }
      .onChange(of: hiddenSelection, initial: true) { _, hidden in
        if hidden { model.reportScopeSelection = .client }
      }
    }
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package struct ReportScopeMenu: View {
  private let document: PortfolioDocument
  @Binding private var scope: ReportScopeSelection
  private let onSelect: () -> Void
  @Environment(\.assetVisibility) private var visibility
  @FocusState private var searchFocused: Bool
  @State private var search = ""
  @State private var category: Category = .all

  fileprivate enum Category: CaseIterable, Hashable {
    case all, accounts, portfolios, groups

    var filterTitle: String {
      switch self {
      case .all: L10n.text("All")
      case .portfolios: L10n.text("Portfolios")
      default: title
      }
    }

    var title: String {
      switch self {
      case .all: L10n.text("Entire Portfolio")
      case .accounts: L10n.text("Accounts")
      case .portfolios: L10n.text("Portfolios with Reference Accounts")
      case .groups: L10n.text("Account Groups")
      }
    }
  }

  fileprivate struct Choice: Identifiable {
    let id: ReportScopeSelection
    let title: String
    let detail: String
    let symbol: String
    fileprivate let category: Category
  }

  fileprivate static func choices(
    document: PortfolioDocument, accounts: [Account], portfolios: [Portfolio]
  ) -> [Choice] {
    let labels = BookingImportLabels(document)
    let entire = Choice(id: .client, title: L10n.text("Entire Portfolio"), detail: L10n.text("Reporting Scope"),
      symbol: "square.grid.2x2", category: .all)
    let accountChoices = accounts.map {
      Choice(id: .account($0.id), title: labels.account($0.id),
        detail: assetStatusLabel(L10n.text("Account"), retired: $0.retired),
        symbol: "building.columns", category: .accounts)
    }
    let portfolioChoices = portfolios.map {
      Choice(id: .portfolio($0.id), title: labels.portfolio($0.id),
        detail: assetStatusLabel(L10n.text("Portfolio with Reference Account"), retired: $0.retired),
        symbol: "briefcase", category: .portfolios)
    }
    let groupChoices = (document.portfolioGroups ?? []).map {
      Choice(id: .group($0.id), title: $0.name, detail: L10n.text("Account Group"),
        symbol: "folder", category: .groups)
    }
    return [entire] + accountChoices + portfolioChoices + groupChoices
  }

  package init(
    document: PortfolioDocument, scope: Binding<ReportScopeSelection>,
    onSelect: @escaping () -> Void = {}
  ) {
    self.document = document
    _scope = scope
    self.onSelect = onSelect
  }

  package var body: some View {
    let options = Self.choices(document: document, accounts: visibility.accounts(in: document),
      portfolios: visibility.portfolios(in: document))
    let query = WorkbenchFormat.trimmed(search)
    let matches = options.filter {
      (category == .all || $0.category == category)
        && (query.isEmpty || "\($0.title) \($0.detail)".localizedStandardContains(query))
    }
    let sectionCount = Set(matches.filter { $0.category != .all }.map(\.category)).count
    let height = min(CGFloat(300), max(CGFloat(90), CGFloat(matches.count * 54 + sectionCount * 26)))
    SelectionPopover(
      title: L10n.text("Reporting Scope"), listHeight: height,
      emptyMessage: matches.isEmpty ? L10n.text("No matching accounts or portfolios") : nil
    ) {
      TextField(L10n.text("Search accounts or portfolios …"), text: $search)
        .focused($searchFocused)
    } filters: {
      Picker(L10n.text("Type"), selection: $category) {
        ForEach(Category.allCases.filter { section in
          section != .groups || options.contains { $0.category == .groups }
        }, id: \.self) { Text($0.filterTitle).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
    } rows: {
      ForEach(Category.allCases, id: \.self) { category in
        let choices = matches.filter { $0.category == category }
        if !choices.isEmpty {
          if category != .all { SelectionGroupHeading(category.title) }
          ForEach(choices) { choice in
            SelectionOptionRow(title: choice.title, detail: choice.detail, symbol: choice.symbol,
              selected: choice.id == scope, action: {
                scope = choice.id
                onSelect()
              }) { EmptyView() }
          }
        }
      }
    } footer: {
      EmptyView()
    }
    .defaultFocus($searchFocused, true)
  }
}

package struct PeriodPicker: View {
  @ObservedObject package var model: FeatureModel

  package var body: some View {
    ChartPeriodControl(
      period: $model.period, dates: min(model.customStartDate, model.valuationDate)...model.valuationDate
    ) { dates in
      model.valuationDate = dates.upperBound
      model.customStartDate = dates.lowerBound
    }
    .accessibilityIdentifier("report.period")
    .guidanceTarget("period")
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package struct HoldingsTable: View {
  package static var loadingColumns: [String] {
    [L10n.text("Security"), L10n.text("Shares"), L10n.text("Quote"),
      L10n.text("Market Value"), L10n.text("Capital Gain")]
  }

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
