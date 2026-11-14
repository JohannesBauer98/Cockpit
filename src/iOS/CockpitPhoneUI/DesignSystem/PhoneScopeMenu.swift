import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

/// The journal and reports use different scope types but present the same searchable picker.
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
  @State private var showing = false
  @State private var search = ""

  private struct Choice: Identifiable {
    let id: String
    let name: String
    let scope: Scope
  }

  private var sections: [(String, [Choice])] {
    [(L10n.text("Accounts"), choices(document.accounts.filter(includesAccount).map {
      Choice(id: $0.id, name: assetStatusLabel($0.name, retired: $0.retired), scope: account($0.id))
    })), (portfolioSection, choices(document.portfolios.filter(includesPortfolio).map {
      Choice(id: $0.id, name: assetStatusLabel($0.name, retired: $0.retired), scope: portfolio($0.id))
    })), (L10n.text("Account Groups"), choices((document.portfolioGroups ?? []).map {
      Choice(id: $0.id, name: $0.name, scope: group($0.id))
    }))]
  }

  private func choices(_ values: [Choice]) -> [Choice] {
    let grouped = Dictionary(grouping: values, by: \.name)
    return values.map { item in
      let matches = grouped[item.name, default: []]
      guard matches.count > 1 else { return item }
      var length = min(6, item.id.count)
      while length < item.id.count && matches.contains(where: {
        $0.id != item.id && $0.id.suffix(length) == item.id.suffix(length)
      }) { length += 1 }
      return Choice(id: item.id, name: "\(item.name) · ID \(item.id.suffix(length))", scope: item.scope)
    }
  }

  private var title: String {
    sections.lazy.flatMap { $0.1 }.first { $0.scope == selection }?.name ?? allTitle
  }

  var body: some View {
    Button {
      search = ""
      showing = true
    } label: {
      if let fieldSymbol {
        SelectionFieldLabel(title: title, symbol: fieldSymbol, active: selection != all, wraps: true)
      } else {
        PhoneCompactLabel(title: title, symbol: "scope", menuChevron: true)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .sheet(isPresented: $showing) {
      NavigationStack {
        let query = WorkbenchFormat.trimmed(search)
        let matching = sections.map { name, options in
          (name, options.filter { query.isEmpty || $0.name.localizedStandardContains(query) })
        }
        let showsAll = query.isEmpty || allTitle.localizedStandardContains(query)
        VStack(spacing: 0) {
          PhoneSearchField(title: L10n.text("Search"), prompt: L10n.text("Search"), text: $search)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .accessibilityIdentifier("phone.scope.search")
          List {
            if showsAll { choice(allTitle, all) }
            ForEach(matching.indices, id: \.self) { index in
              if !matching[index].1.isEmpty {
                Section(matching[index].0) {
                  ForEach(matching[index].1) { item in choice(item.name, item.scope) }
                }
              }
            }
            if !showsAll && matching.allSatisfy({ $0.1.isEmpty }) {
              Text(L10n.text("No results")).foregroundStyle(.secondary)
            }
          }
          .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle(L10n.text("Select Scope"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(L10n.text("Cancel")) { showing = false }
          }
        }
      }
    }
  }

  private func choice(_ title: String, _ scope: Scope) -> some View {
    Button { select(scope); showing = false } label: {
      if selection == scope { Label(title, systemImage: "checkmark") }
      else { Text(title) }
    }.accessibilityAddTraits(selection == scope ? .isSelected : [])
  }
}

struct PhoneReportScopeMenu: View {
  @Environment(\.assetVisibility) private var visibility
  let document: PortfolioDocument
  @Binding var selection: ReportScopeSelection

  private var hiddenSelection: Bool {
    switch selection {
    case .account(let id): !visibility.accounts(in: document).contains { $0.id == id }
    case .portfolio(let id): !visibility.portfolios(in: document).contains { $0.id == id }
    case .client, .group: false
    }
  }

  var body: some View {
    PhoneScopeMenu(document: document, all: ReportScopeSelection.client,
      allTitle: L10n.text("Entire Portfolio"), selection: selection,
      account: ReportScopeSelection.account, portfolio: ReportScopeSelection.portfolio,
      group: ReportScopeSelection.group, includesAccount: { visibility.includes(retired: $0.retired) },
      includesPortfolio: { visibility.includes(retired: $0.retired) },
      select: { selection = $0 },
      portfolioSection: L10n.text("Portfolios with Reference Accounts"),
      fieldSymbol: "square.grid.2x2")
      .onChange(of: hiddenSelection, initial: true) { _, hidden in
        if hidden { selection = .client }
      }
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
