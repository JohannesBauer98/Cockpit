import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneSecuritiesDirectory: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.colorScheme) private var scheme
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void

  @State private var search = ""
  @State private var watchlist = ""
  @State private var onlyInactive = false
  @State private var showingHoldings = false
  @State private var sort = DirectorySort.name
  @State private var ascending = true
  @State private var selecting = false
  @State private var selection = Set<String>()
  @State private var statusChange: StatusChange?

  private struct StatusChange {
    let ids: Set<String>
    let retired: Bool
    let stamp: DocumentStamp
  }

  private enum DirectorySort: String, CaseIterable, Identifiable {
    case name = "Security", ticker = "Ticker", currency = "Currency", quote = "Latest Quote", status = "Status"
    var id: Self { self }

    var comparator: TableColumnSort<Security> {
      switch self {
      case .name: .text("name", { $0.name })
      case .ticker: .text("ticker", { $0.ticker })
      case .currency: .text("currency", { $0.currency })
      case .quote: .decimal("quote", { lastPrice($0)?.value })
      case .status: .text("status", { $0.retired == true ? L10n.text("Inactive") : L10n.text("Active") })
      }
    }
  }

  var body: some View {
    let document = model.document
    let list = document.watchlists.first { $0.id == watchlist }
    let filter = SecurityFilter(search: search,
      visibility: visibility == .all && onlyInactive ? .inactive : visibility,
      members: list.map { Set($0.securityIds) })
    let column = (hidden && sort == .quote ? DirectorySort.name : sort).comparator
    let rows = sortedTableRows(document.securities.filter(filter.includes),
      using: [ascending ? column : column.reversedOrder], hidingFinancialValues: hidden)
    let selected = selectedSecurities(selection, visible: rows)
    let watchlistIDs = list.map { Set($0.securityIds) }
    let directoryTargets = watchlistIDs.map { selectedSecurities($0, visible: document.securities) }
      ?? document.securities.filter { $0.retired != true }
    let quoteTargets = model.quoteUpdating
      ? document.securities.filter { model.quoteSecurityIDs.contains($0.id) }
      : selecting ? selected : directoryTargets
    let dividendTargets = selecting ? Set(selected.map(\.id)) : watchlistIDs

    VStack(alignment: .leading, spacing: 10) {
      Picker(L10n.text("View"), selection: $showingHoldings) {
        Text(L10n.text("Security Details")).tag(false)
        Text(L10n.text("Holdings", key: "report.balances")).tag(true)
      }.pickerStyle(.segmented).accessibilityIdentifier("phone.securities.view")
      if showingHoldings {
        Button { push(.reportSettings) } label: {
          PhoneCompactLabel(title: L10n.text("Report settings"), symbol: "calendar")
        }.buttonStyle(.plain)
        DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(model.overview))
        PhoneHoldings(push: push)
      } else {
        HStack(spacing: 8) {
          PhoneSearchField(title: L10n.text("Search securities"),
            prompt: L10n.text("Name, ISIN or ticker"), text: $search)
          Button { push(.editEntity(.security, nil)) } label: {
            PhoneCompactLabel(title: L10n.text("Add security"), symbol: "plus", strong: true, iconOnly: true)
          }.buttonStyle(.plain)
        }
        PhoneControlGroup {
          Button { push(.securityDiscovery) } label: {
            PhoneCompactLabel(title: L10n.text("Provider search"), symbol: "globe")
          }.buttonStyle(.plain).accessibilityIdentifier("phone.security.discover")
          Spacer(minLength: 0)
          Menu {
            Picker(L10n.text("Watchlist"), selection: $watchlist) {
              Text(L10n.text("All securities")).tag("")
              ForEach(document.watchlists) { Text($0.name).tag($0.id) }
            }
            if visibility == .all { Toggle(L10n.text("Inactive only"), isOn: $onlyInactive) }
          } label: {
            PhoneCompactLabel(title: L10n.text("Filters"), symbol: onlyInactive || list != nil
              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease", iconOnly: true)
          }.accessibilityIdentifier("phone.securities.watchlist")
            .accessibilityValue(list?.name ?? L10n.text(onlyInactive ? "Inactive only" : "All securities"))
            .disabled(document.watchlists.isEmpty && visibility != .all)
          Menu {
            Picker(L10n.text("Sort by"), selection: $sort) {
              ForEach(DirectorySort.allCases.filter { !hidden || $0 != .quote }) { Text(L10n.text($0.rawValue)).tag($0) }
            }
            Toggle(L10n.text("Ascending"), isOn: $ascending)
          } label: {
            PhoneCompactLabel(title: L10n.text("Sort by"), symbol: "arrow.up.arrow.down", iconOnly: true)
          }.accessibilityIdentifier("phone.securities.sort")
        }
        if let list {
          Text(list.name).font(.caption).foregroundStyle(.secondary)
        }
        if onlyInactive {
          Text(L10n.text("Inactive only")).font(.caption).foregroundStyle(.secondary)
        }
        if model.quoteUpdating { PhoneQuoteRefresh(securities: quoteTargets) }
        if model.dividendUpdating {
          PhoneDividendRefresh(securityID: nil, selection: dividendTargets, push: push)
        }
        VStack(alignment: .leading, spacing: 6) {
          if selecting || !rows.isEmpty {
            directorySelection(rows, selected: selected)
          }
          if rows.isEmpty {
            PhoneEmpty(title: L10n.text("No securities found"), symbol: "magnifyingglass")
          } else {
            PhoneCard {
              ForEach(rows) { security in
                let checked = selection.contains(security.id)
                Button {
                  if selecting {
                    if checked { selection.remove(security.id) } else { selection.insert(security.id) }
                  } else { push(.security(security.id)) }
                } label: {
                  PhoneRow(title: security.name,
                    detail: [security.ticker, security.isin, security.wkn, security.currency,
                      security.retired == true ? L10n.text("Inactive") : nil].compactMap { $0 }.joined(separator: " · "),
                    symbol: selecting ? (checked ? "checkmark.circle.fill" : "circle") : "chart.line.uptrend.xyaxis",
                    value: WorkbenchFormat.quote(lastPrice(security)?.value, security.currency), next: !selecting)
                }.buttonStyle(.plain).accessibilityAddTraits(checked ? .isSelected : [])
                if security.id != rows.last?.id { Divider().padding(.leading, 54) }
              }
            }
          }
        }
        if !model.quoteUpdating { PhoneQuoteRefresh(securities: quoteTargets) }
        if !model.dividendUpdating {
          PhoneDividendRefresh(securityID: nil, selection: dividendTargets, push: push)
        }
      }
    }
    .onChange(of: document.watchlists.map(\.id)) { _, ids in if !ids.contains(watchlist) { watchlist = "" } }
    .onChange(of: rows.map(\.id)) { _, ids in selection.formIntersection(ids) }
    .onChange(of: visibility) { if visibility != .all { onlyInactive = false } }
    .onChange(of: hidden) { if hidden && sort == .quote { sort = .name } }
    .confirmationDialog(L10n.text("Change security status?"),
      isPresented: Binding(get: { statusChange != nil }, set: { if !$0 { statusChange = nil } }),
      titleVisibility: .visible, presenting: statusChange) { change in
        Button(L10n.text(change.retired ? "Set inactive" : "Activate")) {
          mutate(L10n.text(change.retired ? "Securities deactivated" : "Securities activated"), stamp: change.stamp) {
            try changeSecurityStatus(change.ids, retired: change.retired, in: &$0)
          }
        }
      } message: { change in
        Text(L10n.text("Selected securities affected: %@", String(change.ids.count)))
      }
  }

  private func directorySelection(_ rows: [Security], selected: [Security]) -> some View {
    PhoneControlGroup {
      if selected.isEmpty {
        Text(rows.count == 1 ? L10n.text("1 security") : L10n.text("%@ securities", String(rows.count)))
          .font(.footnote).foregroundStyle(.secondary)
      } else {
        selectionActions(selected)
      }
      Spacer(minLength: 0)
      Button(selecting ? L10n.text("Done") : L10n.text("Select securities")) {
        selecting.toggle()
        if !selecting { selection = [] }
      }.font(.subheadline.weight(.semibold)).foregroundStyle(PhoneTheme.accent(scheme)).frame(minHeight: 44)
        .accessibilityIdentifier("phone.securities.select")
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
              mutate(L10n.text("Watchlist %@ changed", list.name), stamp: stamp) {
                try changeWatchlistMembership(ids, watchlistId: list.id, adding: true, in: &$0)
              }
            }
          }
        }
      }
      if !removing.isEmpty {
        Menu(L10n.text("Remove from watchlist")) {
          ForEach(removing) { list in
            Button(list.name) {
              mutate(L10n.text("Watchlist %@ changed", list.name), stamp: stamp) {
                try changeWatchlistMembership(ids, watchlistId: list.id, adding: false, in: &$0)
              }
            }
          }
        }
      }
      Button(L10n.text("Clear selection")) { selection = [] }
    } label: {
      Label(L10n.text("%@ selected", String(ids.count)), systemImage: "ellipsis.circle").frame(minHeight: 44)
    }.accessibilityIdentifier("phone.securities.actions")
  }

  private func mutate(_ description: String, stamp: DocumentStamp,
                      _ change: (inout PortfolioDocument) throws -> Int) {
    guard model.session.requireCurrentDocument(stamp) else { return }
    _ = model.session.updateDocument(description) { _ = try change(&$0) }
  }
}
