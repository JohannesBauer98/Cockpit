import AppContracts
import AppInterface
import DesignSystem
import Foundation
import SwiftUI

package enum DashboardLibraryCategory: CaseIterable {
  case all, charts, metrics, other

  package var title: String {
    switch self {
    case .all: L10n.text("All")
    case .charts: L10n.text("Charts")
    case .metrics: L10n.text("Metrics")
    case .other: L10n.text("Other")
    }
  }

  package var symbol: String {
    switch self {
    case .all: "rectangle.3.group"
    case .charts: "chart.xyaxis.line"
    case .metrics: "number"
    case .other: "list.bullet"
    }
  }

  package static func category(for kind: DashboardWidgetKind) -> Self {
    switch kind {
    case .drawdownChart, .returnChart, .assetChart, .holdingsChart, .clientSeriesChart,
      .taxonomyChart, .monthlyReturnHeatmap, .yearlyReturnHeatmap, .earningsHeatmap,
      .yearlyEarnings, .quarterlyEarnings, .monthlyEarnings, .earningsByTaxonomy,
      .investmentsHeatmap, .taxesHeatmap, .feesHeatmap, .activityChart, .targetChart,
      .rebalancingChart:
      .charts
    case .totalSum, .ttwr, .ttwrAnnualized, .irr, .absoluteChange, .delta, .absoluteDelta,
      .savings, .investedCapital, .fire, .absoluteInvestedCapital, .ratio, .maxDrawdown,
      .currentDrawdown, .drawdownDuration, .volatility, .annualVolatility, .sharpe,
      .semiVolatility, .tradeHoldingPeriod, .tradeTurnover, .taxRate, .feeRate,
      .exchangeRate, .latestPrice, .distanceFromHigh, .allTimeHigh:
      .metrics
    case .heading, .description, .monthlyTransfers, .calculation, .topContributors,
      .topContributorsReturn, .earnings, .dividendEvents, .tradeStatistics, .tradeProfitLoss,
      .currentDate, .collapsibleSection, .limitExceeded, .followUp, .eventList, .website, .spacer:
      .other
    }
  }

  package static func widgets(matching query: String, category selected: Self)
    -> [DashboardWidgetKind]
  {
    let featured: [DashboardWidgetKind] = [.assetChart, .holdingsChart, .returnChart, .maxDrawdown]
    let rest = DashboardWidgetKind.allCases.filter { !featured.contains($0) }.sorted {
      $0.label.localizedStandardCompare($1.label) == .orderedAscending
    }
    let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return (featured + rest).filter { kind in
      (selected == .all || selected == category(for: kind))
        && (search.isEmpty || kind.label.localizedStandardContains(search)
          || kind.rawValue.localizedStandardContains(search))
    }
  }
}

package struct DashboardWidgetLibrary: View {
  package let columnCount: Int
  @Binding package var targetColumn: Int
  @Binding package var filter: DashboardLibraryCategory
  @Binding package var query: String
  @FocusState.Binding package var searchFocused: Bool
  package let dragChanged: (DashboardEditorDrag) -> Void
  package let dragEnded: (DashboardEditorDrag.Item, CGPoint) -> Void
  package let dragCancelled: (DashboardEditorDrag.Item) -> Void
  package let add: (DashboardWidgetKind) -> Void

  package var body: some View {
    let kinds = DashboardLibraryCategory.widgets(matching: query, category: filter)
    return VStack(alignment: .leading, spacing: 9) {
      Text(L10n.text("Widget Library")).font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField(L10n.text("Search Widgets"), text: $query)
          .focused($searchFocused)
          .accessibilityIdentifier("dashboard-editor-search")
      }
      Picker(L10n.text("Widget Category"), selection: $filter) {
        ForEach(DashboardLibraryCategory.allCases, id: \.self) { category in
          Text(category.title).tag(category)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      if columnCount > 1 {
        Picker(L10n.text("Add to"), selection: $targetColumn) {
          ForEach(0..<columnCount, id: \.self) {
            Text(L10n.text("Column %@", String($0 + 1))).tag($0)
          }
        }
      }
      if kinds.isEmpty {
        Text(L10n.text("No widgets match your search."))
          .font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
      } else {
        ScrollView {
          LazyVStack(spacing: 6) {
            ForEach(kinds) { kind in libraryRow(kind) }
          }
          .padding(1)
        }
      }
      Text(L10n.text("Drag a widget into a column or use its plus button."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func libraryRow(_ kind: DashboardWidgetKind) -> some View {
    let symbol =
      switch kind {
      case .holdingsChart: "chart.pie"
      case .returnChart: "chart.bar.xaxis"
      case .maxDrawdown: "chart.line.downtrend.xyaxis"
      default: DashboardLibraryCategory.category(for: kind).symbol
      }
    let summary =
      switch kind {
      case .assetChart: L10n.text("Track the value of your portfolio.")
      case .holdingsChart: L10n.text("See how your holdings are distributed.")
      case .returnChart: L10n.text("Follow returns over time.")
      case .maxDrawdown: L10n.text("See the largest drop from a previous high.")
      default: nil as String?
      }
    return HStack(spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: symbol)
          .frame(width: 22).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(kind.label).font(.subheadline.weight(.medium))
          if let summary { Text(summary).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(minHeight: 29)
      .contentShape(Rectangle())
      .dashboardDrag(
        .library(kind), title: kind.label, symbol: symbol,
        changed: dragChanged, ended: dragEnded, cancelled: dragCancelled)
      Button {
        add(kind)
      } label: {
        Image(systemName: "plus").frame(width: 14)
      }
      .help(L10n.text("Add %@", kind.label))
      .accessibilityLabel(L10n.text("Add %@", kind.label))
      .accessibilityIdentifier("dashboard-editor-library-\(kind.rawValue)")
    }
    .padding(7)
    .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 8))
    .overlay {
      RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.panelBorder)
        .allowsHitTesting(false)
    }
  }

  package init(
    columnCount: Int, targetColumn: Binding<Int>, filter: Binding<DashboardLibraryCategory>,
    query: Binding<String>, searchFocused: FocusState<Bool>.Binding,
    dragChanged: @escaping (DashboardEditorDrag) -> Void,
    dragEnded: @escaping (DashboardEditorDrag.Item, CGPoint) -> Void,
    dragCancelled: @escaping (DashboardEditorDrag.Item) -> Void,
    add: @escaping (DashboardWidgetKind) -> Void
  ) {
    self.columnCount = columnCount
    self._targetColumn = targetColumn
    self._filter = filter
    self._query = query
    self._searchFocused = searchFocused
    self.dragChanged = dragChanged
    self.dragEnded = dragEnded
    self.dragCancelled = dragCancelled
    self.add = add
  }
}
