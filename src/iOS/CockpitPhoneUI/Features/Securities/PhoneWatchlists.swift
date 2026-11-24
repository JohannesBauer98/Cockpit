import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneWatchlists: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  let push: (PhoneRoute) -> Void

  var body: some View {
    let lists = model.document.watchlists
    let membership = WatchlistMembership(lists: lists, securities: visibility.securities(in: model.document))
    PhoneAction(title: L10n.text("Add watchlist"), symbol: "plus") { push(.editEntity(.watchlist, nil)) }
      .accessibilityIdentifier("phone.watchlist.new")
    if lists.isEmpty {
      PhoneEmpty(title: L10n.text("No watchlists"), symbol: "star",
        detail: L10n.text("Create a list for securities you want to follow."))
    } else {
      PhoneSection(L10n.text("My Watchlists")) {
        PhoneCard {
          row(L10n.text("All Watchlists"), count: membership.all.count, icon: "list.bullet", route: .watchlistAll)
            .accessibilityIdentifier("phone.watchlist.all")
          ForEach(lists) { list in
            Divider().padding(.leading, 54)
            row(list.name, count: membership.byList[list.id, default: []].count, icon: "star", route: .watchlist(list.id))
          }
        }
      }
    }
  }

  private func row(_ name: String, count: Int, icon: String, route: PhoneRoute) -> some View {
    Button { push(route) } label: {
      PhoneRow(title: name, detail: L10n.text("Visible securities: %@", String(count)), symbol: icon, next: true)
    }.buttonStyle(.plain)
  }
}

struct PhoneWatchlistMembers: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @State private var sort = Sort.list
  let list: Watchlist?
  let push: (PhoneRoute) -> Void

  private enum Sort: CaseIterable {
    case list, name, identifier, currency

    var title: String {
      switch self {
      case .list: L10n.text("List order")
      case .name: L10n.text("Name")
      case .identifier: L10n.text("Identifier")
      case .currency: L10n.text("Currency")
      }
    }

    func rows(_ rows: [Security]) -> [Security] {
      if self == .list { return rows }
      func key(_ item: Security) -> String {
        switch self {
        case .list, .name: item.name
        case .identifier: watchlistIdentifier(item) ?? ""
        case .currency: item.currency
        }
      }
      return rows.sorted {
        let comparison = key($0).localizedStandardCompare(key($1))
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return $0.name.localizedStandardCompare($1.name) == .orderedAscending
      }
    }
  }

  var body: some View {
    let membership = WatchlistMembership(lists: model.document.watchlists,
      securities: visibility.securities(in: model.document))
    let visible = list.map { membership.byList[$0.id, default: []] } ?? membership.all
    PhoneQuoteRefresh(securities: visible)
    PhoneSection(L10n.text("Visible securities: %@", String(visible.count))) {
      if visible.isEmpty {
        let assigned = list.map { !$0.securityIds.isEmpty } ?? membership.hasAssignments
        PhoneEmpty(title: L10n.text(assigned ? "No visible securities." : "No securities assigned yet."), symbol: "star")
      } else {
        PhoneCard {
          Picker(L10n.text("Sort by"), selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { Text($0.title).tag($0) }
          }.phoneControlRow()
          ForEach(sort.rows(visible)) { item in
            Divider().padding(.leading, 54)
            Button { push(.security(item.id)) } label: {
              PhoneRow(title: assetStatusLabel(item.name, retired: item.retired),
                detail: [watchlistIdentifier(item), item.currency].compactMap { $0 }.joined(separator: " · "),
                symbol: "chart.line.uptrend.xyaxis", next: true)
            }.buttonStyle(.plain).accessibilityIdentifier("phone.watchlist.member.\(item.id)")
          }
        }
      }
    }
  }
}
