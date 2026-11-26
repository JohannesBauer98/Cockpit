import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneMenu: View {
  let push: (PhoneRoute) -> Void

  var body: some View {
    group(L10n.text("Portfolio"), sections: [.transactions, .accounts, .groups, .watchlists, .plans])
    group(L10n.text("Analysis"), sections: [.dashboards, .allocation, .payments, .trades, .currencies])
    PhoneSection(L10n.text("Manage App")) {
      PhoneCard {
        link(L10n.text("Switch portfolio"), symbol: "folder", route: .documents)
          .accessibilityIdentifier("phone.manage.switch-portfolio")
        Divider().padding(.leading, 54)
        sectionLink(.transfer)
        Divider().padding(.leading, 54)
        sectionLink(.settings)
        Divider().padding(.leading, 54)
        link(L10n.text("Get started"), symbol: "sparkles", route: .onboarding)
      }
    }
  }

  private func sectionLink(_ section: AppSection) -> some View {
    link(section.phoneTitle, symbol: section.icon, route: .section(section))
      .accessibilityIdentifier("phone.section.\(section.rawValue)")
  }

  private func group(_ title: String, sections: [AppSection]) -> some View {
    PhoneSection(title) {
      PhoneCard {
        ForEach(sections) { section in
          sectionLink(section)
          if section != sections.last { Divider().padding(.leading, 54) }
        }
      }
    }
  }
  private func link(_ title: String, symbol: String, route: PhoneRoute) -> some View {
    Button { push(route) } label: { PhoneRow(title: title, symbol: symbol, next: true) }
      .buttonStyle(.plain)
  }
}

struct PhoneSectionPage: View {
  @Binding var showsClassifications: Bool
  @Binding var selectedTaxonomy: String
  @Binding var showsSecuritiesHoldings: Bool
  @EnvironmentObject private var model: PhoneModel
  let section: AppSection
  @Binding var tradeFilters: PhoneTradeFilters
  let push: (PhoneRoute) -> Void

  var body: some View {
    switch section {
    case .securities:
      PhoneSecuritiesDirectory(showingHoldings: $showsSecuritiesHoldings, push: push,
        initialSelection: model.showsPreviewSecuritySelection
          ? Set(model.document.securities.prefix(2).map(\.id)) : [])
    case .accounts: PhoneLedgerList(push: push)
    case .groups: entities(.group)
    case .watchlists: PhoneWatchlists(push: push)
    case .plans: entities(.plan)
    case .transactions: PhoneBookingList(push: push)
    case .allocation: PhoneAllocation(showsClassifications: $showsClassifications, taxonomy: $selectedTaxonomy, push: push)
    case .trades: PhoneTrades(filters: $tradeFilters, push: push)
    case .payments: PhonePayments(push: push)
    case .currencies: PhoneCurrencies()
    // These destinations are composed directly in PhoneRootView.
    case .overview, .performance, .dashboards, .transfer, .settings: EmptyView()
    }
  }

  private func entities(_ entity: PhoneEntity) -> some View {
    let rows = entity.rows(model.document)
    return VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      PhoneAction(title: L10n.text("Add %@", entity.title), symbol: "plus") { push(.editEntity(entity, nil)) }
      if rows.isEmpty { PhoneEmpty(title: L10n.text("Nothing here yet"), symbol: entity.icon) }
      else {
        PhoneCard {
          ForEach(rows) { row in
            Button { push(entity.route(row.id)) } label: {
              PhoneRow(title: row.name, detail: row.detail, symbol: entity.icon, next: true)
            }.buttonStyle(.plain)
            Divider().padding(.leading, 54)
          }
        }
      }
    }
  }
}
