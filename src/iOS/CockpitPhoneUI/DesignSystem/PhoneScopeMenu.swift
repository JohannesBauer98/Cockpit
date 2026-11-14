import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

/// The journal and reports use different scope types but present the same menu.
struct PhoneScopeMenu<Scope: Equatable>: View {
  let document: PortfolioDocument
  let all: Scope
  let allTitle: String
  let selection: Scope
  let account: (String) -> Scope
  let portfolio: (String) -> Scope
  let group: (String) -> Scope
  let includesAccount: (Account) -> Bool
  let includesPortfolio: (Portfolio) -> Bool
  let select: (Scope) -> Void
  var portfolioSection: String = L10n.text("Portfolios")
  var fieldSymbol: String? = nil

  private var title: String {
    if let item = document.accounts.first(where: { account($0.id) == selection }) { return item.name }
    if let item = document.portfolios.first(where: { portfolio($0.id) == selection }) { return item.name }
    if let item = document.portfolioGroups?.first(where: { group($0.id) == selection }) { return item.name }
    return allTitle
  }

  var body: some View {
    Menu {
      choice(allTitle, all)
      Section(L10n.text("Accounts")) {
        ForEach(document.accounts.filter(includesAccount)) {
          choice(assetStatusLabel($0.name, retired: $0.retired), account($0.id))
        }
      }
      Section(portfolioSection) {
        ForEach(document.portfolios.filter(includesPortfolio)) {
          choice(assetStatusLabel($0.name, retired: $0.retired), portfolio($0.id))
        }
      }
      Section(L10n.text("Account Groups")) {
        ForEach(document.portfolioGroups ?? []) { choice($0.name, group($0.id)) }
      }
    } label: {
      if let fieldSymbol {
        SelectionFieldLabel(title: title, symbol: fieldSymbol, active: selection != all, wraps: true)
      } else {
        PhoneCompactLabel(title: title, symbol: "scope", menuChevron: true)
      }
    }
  }

  private func choice(_ title: String, _ scope: Scope) -> some View {
    Button { select(scope) } label: {
      if selection == scope { Label(title, systemImage: "checkmark") }
      else { Text(title) }
    }
  }
}

struct PhoneReportScopeMenu: View {
  let document: PortfolioDocument
  @Binding var selection: ReportScopeSelection

  var body: some View {
    PhoneScopeMenu(document: document, all: ReportScopeSelection.client,
      allTitle: L10n.text("Entire Portfolio"), selection: selection,
      account: ReportScopeSelection.account, portfolio: ReportScopeSelection.portfolio,
      group: ReportScopeSelection.group, includesAccount: { _ in true }, includesPortfolio: { _ in true },
      select: { selection = $0 },
      portfolioSection: L10n.text("Portfolios with Reference Accounts"),
      fieldSymbol: "square.grid.2x2")
  }
}

/// Report scope stays above chart and table controls so it is easy to find on each report.
struct PhoneReportScopeControls: View {
  @EnvironmentObject private var model: PhoneModel
  var accessibilityID = "phone.analysis.scope"
  let openSettings: () -> Void

  var body: some View {
    PhoneControlGroup {
      PhoneReportScopeMenu(document: model.document, selection: $model.reportScopeSelection)
        .accessibilityIdentifier(accessibilityID)
      PhoneChartReportSettingsButton(action: openSettings)
        .accessibilityIdentifier("phone.analysis.settings")
    }
  }
}

struct PhoneChartReportSettingsButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ChartControlLabel(L10n.text("Report settings"), symbol: "gearshape", iconOnly: true)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text("Report settings"))
  }
}
