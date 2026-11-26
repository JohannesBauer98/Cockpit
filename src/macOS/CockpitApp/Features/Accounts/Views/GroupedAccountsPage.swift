import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

package struct GroupedAccountsPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  package let onSecurity: (String) -> Void
  package let openBookings: (LedgerDetailTarget) -> Void
  @State private var selectedId: String?
  @State private var editor: EditableItem<PortfolioGroup>?
  @State private var overview: Overview?
  @State private var completed: AnalysisKey?
  @State private var error: String?
  @State private var returnChart = false

  package var body: some View {
    let groups = model.document.portfolioGroups ?? []
    let selected = groups.first { $0.id == selectedId } ?? groups.first
    let key = AnalysisKey(model, selection: selected?.id ?? "")
    let pending = previewsReportLoading || completed != key
    let overview = pending ? nil : overview
    let hasMembers = !model.document.accounts.isEmpty || !model.document.portfolios.isEmpty
    if let selected {
      ContextPageTitle(
        title: selected.name, subtitle: L10n.text("Account Groups"),
        switchLabel: L10n.text("Switch account group")
      ) {
        ForEach(groups) { group in
          Button { selectedId = group.id } label: {
            if group.id == selected.id { Label(group.name, systemImage: "checkmark") }
            else { Text(group.name) }
          }
        }
        Divider()
        Button { editor = EditableItem(row: nil) } label: {
          Label(L10n.text("Create group"), systemImage: "plus")
        }.disabled(!hasMembers)
      } options: {
        EmptyView()
      } actions: {
        Button(L10n.text("Edit")) { editor = EditableItem(row: selected) }
        PeriodPicker(model: model)
      }
      DataWarnings(
        title: L10n.text("Notes on imported groups"),
        messages: model.document.warnings.filter { $0.hasPrefix("PP-Gruppe ") })
      if !pending, let error {
        DataWarnings(
          title: L10n.text("Could not value the account group"), messages: [error])
      }
      if pending || overview != nil {
        summary(overview)
        WorkbenchColumns(minimumPrimaryWidth: 430, secondaryWidth: 460, equalHeights: true) {
          history(overview)
          memberPanel(selected, overview: overview, pending: pending)
        }
      } else {
        memberPanel(selected, overview: nil)
      }
      if pending || overview?.holdings.isEmpty == false {
        Panel {
          VStack(alignment: .leading, spacing: 8) {
            PanelTitle(
              L10n.text("Group Holdings"),
              L10n.text("Open positions in the selected portfolios")
            )
            .padding([.horizontal, .top], 14)
            if let overview {
              HoldingsTable(
                holdings: overview.holdings, document: model.document, onSecurity: onSecurity)
            } else {
              ReportTableLoading(titles: HoldingsTable.loadingColumns, rowCount: 4, rowHeight: 37)
            }
          }
        }
      }
    } else {
      PageTitle(
        L10n.text("Account Groups"),
        L10n.text("Analyze selected accounts and portfolios together."))
      DataWarnings(
        title: L10n.text("Notes on imported groups"),
        messages: model.document.warnings.filter { $0.hasPrefix("PP-Gruppe ") })
      Panel {
        EmptyPanel(
          title: L10n.text("No account groups yet"),
          message: L10n.text(
            "A group can report on accounts and portfolios together."),
          symbol: "rectangle.3.group"
        ) {
          if hasMembers {
            Button(L10n.text("Create first group")) { editor = EditableItem(row: nil) }
              .cockpitProminentButtonStyle()
          } else {
            Button(L10n.text("Open Accounts & Portfolios")) { model.selection = .accounts }
          }
        }
      }
    }
    Color.clear.frame(height: 0)
      .task(id: key) { await load(selected, key: key) }
      .sheet(item: $editor) { item in
        PortfolioGroupEditor(original: item.row, model: model) { selectedId = $0 }
      }
  }

  private func load(_ selected: PortfolioGroup?, key: AnalysisKey) async {
    guard let selected else { return }
    let document = model.document
    let base = key.options
    let options = OverviewOptions(
      date: base.date, from: base.from, currency: base.currency, costMethod: base.costMethod)
    do {
      let result = try await calculateReport {
        try calculateGroupOverview(document, group: selected, options: options)
      }
      guard !Task.isCancelled else { return }
      overview = result
      error = nil
    } catch let failure {
      guard !Task.isCancelled else { return }
      overview = nil
      error = failure.localizedDescription
    }
    completed = key
  }

  @ViewBuilder private func summary(_ value: Overview?) -> some View {
    let currency = value?.baseCurrency ?? model.document.baseCurrency
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(value))
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(minimum: 140), spacing: 10), count: 4),
      spacing: 10
    ) {
      MetricCard(
        title: L10n.text("Group assets"),
        value: WorkbenchFormat.money(value?.totalValue, currency),
        detail: L10n.text("As of %@", WorkbenchFormat.dayLabel(value?.date ?? model.options.date)),
        symbol: "rectangle.3.group", isLoading: value == nil)
      MetricCard(
        title: L10n.text("Accounts"),
        value: WorkbenchFormat.money(value?.cashValue, currency),
        detail: L10n.text("Cash balance in report currency"), symbol: "wallet.bifold",
        isLoading: value == nil)
      MetricCard(
        title: L10n.text("Securities"),
        value: WorkbenchFormat.money(value?.securitiesValue, currency),
        detail: L10n.text("Market value in report currency"), symbol: "chart.xyaxis.line",
        isLoading: value == nil)
      MetricCard(
        title: L10n.text("Time-Weighted Rate of Return"),
        value: WorkbenchFormat.percent(value?.twr, signed: true),
        detail: value.map { L10n.text("IRR %@", WorkbenchFormat.percent($0.irr, signed: true)) } ?? L10n.text("IRR"),
        symbol: "waveform.path",
        detailColor: WorkbenchFormat.percentColor(value?.irr), masksValue: false, isLoading: value == nil)
    }
  }

  private func history(_ value: Overview?) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Group Performance"),
          subtitle: returnChart
            ? L10n.text("Cumulative time-weighted rate of return")
            : L10n.text("Market value and cash flows")
        ) {
          Picker(L10n.text("Chart"), selection: $returnChart) {
            Text(L10n.text("Portfolio Value")).tag(false)
            Text(L10n.text("Return")).tag(true)
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 160)
        }
        if let value {
          WealthChart(points: value.timeline, currency: value.baseCurrency, returnSeries: returnChart)
        } else {
          ChartLoadingPlaceholder(height: 225, legendItems: returnChart ? 0 : 2)
        }
      }
      .padding(14)
      .frame(maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private struct Member: Identifiable {
    let id: LedgerDetailTarget
    let name: String
    let role: String
    let weight: Int?
    let detail: String
    let sortValue: String?
  }

  private func memberPanel(_ group: PortfolioGroup, overview: Overview?, pending: Bool = false) -> some View {
    let document = model.document
    let accounts = Set(group.accountIds)
    let portfolioIds = Set(group.portfolioIds)
    let portfolios = visibility.portfolios(in: document).filter { portfolioIds.contains($0.id) }
    let balances = Dictionary(
      uniqueKeysWithValues: (overview?.balances ?? []).map { ($0.accountId, $0) })
    let positions = Dictionary(
      grouping: visibility.visibleHoldings(overview?.holdings ?? [], in: document),
      by: \.portfolioId)
    let rows =
      document.accounts.filter { accounts.contains($0.id) }.map {
        Member(
          id: .account($0.id), name: $0.name, role: L10n.text("Account"),
          weight: group.accountWeight($0.id),
          detail: WorkbenchFormat.money(balances[$0.id]?.balance, $0.currency),
          sortValue: balances[$0.id]?.balance)
      }
      + portfolios.map {
        Member(
          id: .portfolio($0.id), name: assetStatusLabel($0.name, retired: $0.retired),
          role: L10n.text("Portfolio"), weight: group.portfolioWeight($0.id),
          detail: overview == nil
            ? "—" : L10n.text("Open positions: %@", String(positions[$0.id]?.count ?? 0)),
          sortValue: overview == nil ? nil : String(positions[$0.id]?.count ?? 0))
      }
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Members"),
          L10n.text(
            "Accounts: %@ · Portfolios: %@", String(accounts.count), String(portfolios.count))
        )
        .padding([.horizontal, .top], 14)
        if portfolioGroupHasSharedOwnerID(group, in: document) {
          Text(
            L10n.text(
              "An account and a portfolio share an ID. This group can only be saved in Cockpit."
            )
          )
          .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
        }
        if rows.isEmpty {
          EmptyPanel(
            L10n.text("No visible members"),
            L10n.text("Show inactive portfolios under Settings → General."))
        } else {
          SortableTable(rows) { sort in
            TableColumn("Name", sortUsing: sort.text("name", { $0.name })) { row in
              Button(row.name) { openBookings(row.id) }
                .buttonStyle(.plain)
                .foregroundStyle(WorkbenchStyle.teal)
                .fontWeight(.regular)
                .lineLimit(1)
            }.width(min: 135, ideal: 230)
            TableColumn(L10n.text("Type"), sortUsing: sort.text("type", { $0.role })) {
              Text($0.role)
            }.width(min: 67, ideal: 98)
            TableColumn(
              L10n.text("Share"), sortUsing: sort.number("weight", { $0.weight.map(Double.init) })
            ) { row in
              FinancialValue(GroupWeightDraft.display(row.weight)).monospacedDigit()
            }.width(min: 64, ideal: 85)
            TableColumn(
              L10n.text("Balance or holdings"), sortUsing: sort.decimal("balance", { $0.sortValue })
            ) { row in
              LoadingValueLabel(isLoading: pending, width: 68, height: 9,
                loadingLabel: L10n.text("Calculating values")) {
                FinancialValue(row.detail).monospacedDigit()
              }
            }
            .width(min: 115, ideal: 165)
          }.tableStyle(.inset(alternatesRowBackgrounds: true))
            .frame(minHeight: 68, idealHeight: tableHeight(rows.count, rowHeight: 25, maxHeight: 250),
              maxHeight: .infinity)
        }
      }
      .frame(maxHeight: .infinity, alignment: .topLeading)
    }
  }

  package init(
    model: FeatureModel, onSecurity: @escaping (String) -> Void,
    openBookings: @escaping (LedgerDetailTarget) -> Void
  ) {
    self.model = model
    self.onSecurity = onSecurity
    self.openBookings = openBookings
  }
}
