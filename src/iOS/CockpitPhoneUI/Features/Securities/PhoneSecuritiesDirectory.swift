import AppCharts
import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import SwiftUI

struct PhoneSecuritiesDirectory: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var saving = false
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.colorScheme) private var scheme
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @Binding var showingHoldings: Bool
  let push: (PhoneRoute) -> Void

  @State private var search = ""
  @State private var discoveryStamp: DocumentStamp?
  @State private var watchlist = ""
  @State private var onlyInactive = false
  @State private var sort = DirectorySort.name
  @State private var ascending = true
  @State private var selecting = false
  @State private var selection = Set<String>()
  @State private var updatedSelection: [Security] = []
  @State private var statusChange: StatusChange?
  @State private var result: Result?

  init(
    showingHoldings: Binding<Bool>, push: @escaping (PhoneRoute) -> Void,
    initialSelection: Set<String> = []
  ) {
    _showingHoldings = showingHoldings
    self.push = push
    _selecting = State(initialValue: !initialSelection.isEmpty)
    _selection = State(initialValue: initialSelection)
  }

  private struct Query: Equatable, Sendable {
    let stamp: DocumentStamp
    let search: String
    let visibility: AssetVisibility
    let watchlist: String
    let sort: DirectorySort
    let ascending: Bool
    let hidden: Bool
  }

  private struct Row: Identifiable, Sendable {
    let security: Security
    let quote: String?
    let sortQuote: Decimal?
    var id: String { security.id }
  }

  private struct Result {
    let query: Query
    let rows: [Row]
  }

  private struct StatusChange {
    let ids: Set<String>
    let retired: Bool
    let stamp: DocumentStamp
  }

  private enum DirectorySort: String, CaseIterable, Identifiable, Sendable {
    case name = "Security", ticker = "Ticker", currency = "Currency", quote = "Latest Quote", status = "Status"
    var id: Self { self }

    var comparator: TableColumnSort<Row> {
      switch self {
      case .name: .text("name", { $0.security.name })
      case .ticker: .text("ticker", { $0.security.ticker })
      case .currency: .text("currency", { $0.security.currency })
      case .quote: TableColumnSort(id: "quote", financial: true) {
        compareOptional($0.sortQuote, $1.sortQuote) {
          $0 < $1 ? .orderedAscending : $0 > $1 ? .orderedDescending : .orderedSame
        }
      }
      case .status: .text("status", { $0.security.retired == true ? L10n.text("Inactive") : L10n.text("Active") })
      }
    }
  }

  var body: some View {
    let document = model.document
    let list = document.watchlists.first { $0.id == watchlist }
    let query = showingHoldings ? nil : Query(stamp: model.stamp, search: search,
      visibility: visibility == .all && onlyInactive ? .inactive : visibility,
      watchlist: watchlist, sort: hidden && sort == .quote ? .name : sort, ascending: ascending, hidden: hidden)
    let rows = result?.query == query ? result?.rows : nil
    let selected = selection.isEmpty ? [] : (rows ?? []).compactMap { selection.contains($0.id) ? $0.security : nil }
    let dividendTargets = selecting ? Set(selected.map(\.id)) : list.map { Set($0.securityIds) }

    VStack(alignment: .leading, spacing: 10) {
      Picker(L10n.text("View"), selection: $showingHoldings) {
        Text(L10n.text("Security Details")).tag(false)
        Text(L10n.text("Holdings", key: "report.balances")).tag(true)
      }.pickerStyle(.segmented).controlSize(.small).accessibilityIdentifier("phone.securities.view")
      if showingHoldings {
        PhoneHoldings(push: push)
      } else {
        HStack(spacing: 8) {
          PhoneSearchField(title: L10n.text("Search securities"),
            prompt: L10n.text("Name, ISIN or ticker"), text: $search)
          Menu {
            if !document.watchlists.isEmpty {
              Picker(L10n.text("Watchlist"), selection: $watchlist) {
                Text(L10n.text("All securities")).tag("")
                ForEach(document.watchlists) { Text($0.name).tag($0.id) }
              }
            }
            if visibility == .all { Toggle(L10n.text("Inactive only"), isOn: $onlyInactive) }
            Picker(L10n.text("Sort by"), selection: $sort) {
              ForEach(DirectorySort.allCases.filter { !hidden || $0 != .quote }) { Text(L10n.text($0.rawValue)).tag($0) }
            }
            Toggle(L10n.text("Ascending"), isOn: $ascending)
          } label: {
            PhoneCompactLabel(title: L10n.text("Filters"), symbol: onlyInactive || list != nil
              ? "line.3.horizontal.decrease.circle.fill" : "slider.horizontal.3", iconOnly: true)
          }.accessibilityIdentifier("phone.securities.filters")
            .accessibilityValue(list?.name ?? L10n.text(onlyInactive ? "Inactive only" : "All securities"))
          Button { push(.editEntity(.security, nil)) } label: {
            PhoneCompactLabel(title: L10n.text("Add security"), symbol: "plus", strong: true, iconOnly: true)
          }.buttonStyle(.plain)
        }
        PhoneAction(title: L10n.text("Search online"), symbol: "globe", prominent: false) {
          discoveryStamp = model.stamp
        }.accessibilityIdentifier("phone.securities.search-online").disabled(hidden)
          .sheet(isPresented: Binding(get: { discoveryStamp != nil }, set: { if !$0 { discoveryStamp = nil } })) {
            if let stamp = discoveryStamp {
              PhoneSecurityDiscovery(query: search, stamp: stamp) { push(.security($0)) }
            }
          }
        if let list {
          Text(list.name).font(.caption).foregroundStyle(.secondary)
        }
        if onlyInactive {
          Text(L10n.text("Inactive only")).font(.caption).foregroundStyle(.secondary)
        }
        if model.dividendUpdating {
          PhoneDividendRefresh(securityID: nil, selection: dividendTargets)
        }
        VStack(alignment: .leading, spacing: 6) {
          if let rows, !previewsReportLoading {
            if selecting || !rows.isEmpty { directorySelection(count: rows.count, selected: selected) }
            if !updatedSelection.isEmpty {
              PhoneQuoteRefresh(securities: updatedSelection, showsAction: false)
            }
            if rows.isEmpty {
              PhoneEmpty(title: L10n.text("No securities found"), symbol: "magnifyingglass")
            } else {
              PhoneCard(lazy: true) {
                ForEach(rows) { row in
                  directoryRow(row, last: row.id == rows.last?.id)
                }
              }
            }
          } else {
            PhoneCard {
              PhoneLoadingRows(count: 6, rowHeight: 58, loadingLabel: L10n.text("Loading securities…"))
                .accessibilityIdentifier("phone.securities.loading")
            }
          }
        }
        if !model.dividendUpdating {
          PhoneDividendRefresh(securityID: nil, selection: dividendTargets)
        }
      }
    }
    .onChange(of: document.watchlists.map(\.id)) { _, ids in if !ids.contains(watchlist) { watchlist = "" } }
    .task(id: query) {
      guard let query, result?.query != query else { return }
      let members = list.map { Set($0.securityIds) }
      let worker = Task.detached(priority: .userInitiated) {
        Self.prepareRows(document.securities, query: query, members: members)
      }
      let rows = await withTaskCancellationHandler {
        await worker.value
      } onCancel: { worker.cancel() }
      guard !Task.isCancelled, let rows else { return }
      if !selection.isEmpty { selection.formIntersection(rows.map(\.id)) }
      result = Result(query: query, rows: rows)
    }
    .disabled(saving)
    .onChange(of: visibility) { if visibility != .all { onlyInactive = false } }
    .onChange(of: hidden) { if hidden && sort == .quote { sort = .name } }
    .onChange(of: model.stamp.identity) {
      selecting = false
      selection = []
      updatedSelection = []
    }
    .confirmationDialog(L10n.text("Change security status?"),
      isPresented: Binding(get: { statusChange != nil }, set: { if !$0 { statusChange = nil } }),
      titleVisibility: .visible, presenting: statusChange) { change in
        Button(L10n.text(change.retired ? "Set inactive" : "Activate")) {
          Task {
            await mutate(L10n.text(change.retired ? "Securities deactivated" : "Securities activated"), stamp: change.stamp) {
              try changeSecurityStatus(change.ids, retired: change.retired, in: &$0)
            }
          }
        }
      } message: { change in
        Text(L10n.text("Selected securities affected: %@", String(change.ids.count)))
      }
  }

  private nonisolated static func prepareRows(_ securities: [Security], query: Query,
                                                members: Set<String>?) -> [Row]? {
    let filter = SecurityFilter(search: query.search, visibility: query.visibility, members: members)
    var rows: [Row] = []
    for security in securities {
      guard !Task.isCancelled else { return nil }
      guard filter.includes(security) else { continue }
      let quote = query.hidden ? nil : lastPrice(security)?.value
      rows.append(Row(security: security, quote: quote,
        sortQuote: query.sort == .quote ? WorkbenchFormat.decimal(quote) : nil))
    }
    let column = query.sort.comparator
    return sortedTableRows(rows, using: [query.ascending ? column : column.reversedOrder])
  }

  private func directoryRow(_ row: Row, last: Bool) -> some View {
    let security = row.security
    let checked = selection.contains(row.id)
    return VStack(alignment: .leading, spacing: 0) {
      Button {
        if selecting {
          if checked { selection.remove(row.id) } else { selection.insert(row.id) }
        } else { push(.security(row.id)) }
      } label: {
        PhoneRow(title: security.name,
          detail: [security.ticker, security.isin, security.wkn, security.currency,
            security.retired == true ? L10n.text("Inactive") : nil].compactMap { $0 }.joined(separator: " · "),
          symbol: selecting ? (checked ? "checkmark.circle.fill" : "circle") : "chart.line.uptrend.xyaxis",
          value: WorkbenchFormat.quote(row.quote, security.currency), next: !selecting)
      }
      .buttonStyle(.plain)
      .background(PhoneTheme.accent(scheme).opacity(checked ? 0.13 : 0))
      .accessibilityAddTraits(checked ? .isSelected : [])
      if !last { Divider().padding(.leading, 54) }
    }
  }

  private func directorySelection(count: Int, selected: [Security]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(count == 1 ? L10n.text("1 security") : L10n.text("%@ securities", String(count)))
          .font(.footnote).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Button(selecting ? L10n.text("Done") : L10n.text("Select securities")) {
          selecting.toggle()
          if !selecting { selection = [] }
        }.font(.subheadline.weight(.semibold)).foregroundStyle(PhoneTheme.accent(scheme))
          .frame(minHeight: 44).accessibilityIdentifier("phone.securities.select")
      }
      if !selected.isEmpty {
        PhoneBulkSelectionBar(count: selected.count, clearID: "phone.securities.clear-selection",
          clear: { selection = [] }) {
          if selected.contains(where: { hasQuoteSource($0) }) {
            Menu {
              PhoneQuoteUpdateOptions(securities: selected) { mode in
                updatedSelection = selected
                model.updateQuotes(selected, mode: mode)
              }
            } label: {
              PhoneCompactLabel(title: L10n.text("Update quotes"), symbol: "arrow.clockwise", iconOnly: true)
            }.accessibilityLabel(L10n.text("Update quotes"))
              .disabled(model.quoteUpdating)
          }
          selectionActions(selected)
        }
      }
    }
  }

  private func selectionActions(_ securities: [Security]) -> some View {
    let ids = Set(securities.map(\.id))
    let stamp = model.stamp
    let lists = model.document.watchlists
    return Menu {
      if securities.contains(where: { $0.retired == true }) {
        Button(L10n.text("Activate …")) { statusChange = StatusChange(ids: ids, retired: false, stamp: stamp) }
      }
      if securities.contains(where: { $0.retired != true }) {
        Button(L10n.text("Set inactive …")) { statusChange = StatusChange(ids: ids, retired: true, stamp: stamp) }
      }
      let adding = lists.filter { !ids.isSubset(of: Set($0.securityIds)) }
      let removing = lists.filter { !ids.isDisjoint(with: $0.securityIds) }
      if !adding.isEmpty {
        Menu(L10n.text("Add to watchlist")) {
          ForEach(adding) { list in
            Button(list.name) {
              Task {
                await mutate(L10n.text("Watchlist %@ changed", list.name), stamp: stamp) {
                  try changeWatchlistMembership(ids, watchlistId: list.id, adding: true, in: &$0)
                }
              }
            }
          }
        }
      }
      if !removing.isEmpty {
        Menu(L10n.text("Remove from watchlist")) {
          ForEach(removing) { list in
            Button(list.name) {
              Task {
                await mutate(L10n.text("Watchlist %@ changed", list.name), stamp: stamp) {
                  try changeWatchlistMembership(ids, watchlistId: list.id, adding: false, in: &$0)
                }
              }
            }
          }
        }
      }
    } label: {
      PhoneCompactLabel(title: L10n.text("Edit selection"), symbol: "ellipsis", iconOnly: true)
    }.accessibilityIdentifier("phone.securities.actions")
  }

  private func mutate(_ description: String, stamp: DocumentStamp,
                      _ change: (inout PortfolioDocument) throws -> Int) async {
    guard !saving, model.session.requireCurrentDocument(stamp) else { return }
    saving = true
    defer { saving = false }
    _ = await model.session.saveEditorChangesInBackground(description) { _ = try change(&$0) }
  }
}
