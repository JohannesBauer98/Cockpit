import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import SwiftUI

enum BookingScopeCategory: String, CaseIterable, Identifiable {
  case all, accounts, portfolios, groups
  var id: Self { self }
  var title: String {
    switch self {
    case .all: L10n.text("All")
    case .accounts: L10n.text("Accounts")
    case .portfolios: L10n.text("Portfolios")
    case .groups: L10n.text("Account Groups")
    }
  }
}

struct BookingScopeChoice: Identifiable {
  let scope: BookingJournalScope
  let name: String
  let detail: String
  let symbol: String
  let category: BookingScopeCategory
  var id: BookingJournalScope { scope }

  static func choices(
    in document: PortfolioDocument, visibility: AssetVisibility,
    retaining scope: BookingJournalScope
  ) -> [Self] {
    let labels = BookingImportLabels(document)
    let retained: Set<String> = if case .owner(.portfolio(let id)) = scope { [id] } else { [] }
    return [
      Self(
        scope: .all, name: L10n.text("All accounts & portfolios"),
        detail: L10n.text("All transactions"), symbol: "square.grid.2x2", category: .all)
    ]
      + document.accounts.map {
        Self(
          scope: .owner(.account($0.id)), name: labels.account($0.id),
          detail: assetStatusLabel(L10n.text("Account"), retired: $0.retired),
          symbol: "building.columns", category: .accounts)
      }
      + visibility.portfolios(in: document, retaining: retained).map {
        Self(
          scope: .owner(.portfolio($0.id)), name: labels.portfolio($0.id),
          detail: assetStatusLabel(L10n.text("Portfolio"), retired: $0.retired),
          symbol: "briefcase", category: .portfolios)
      }
      + (document.portfolioGroups ?? []).map {
        Self(
          scope: .group($0.id), name: $0.name, detail: L10n.text("Account Group"),
          symbol: "folder", category: .groups)
      }
  }

  func matches(_ query: String, category: BookingScopeCategory) -> Bool {
    let search = WorkbenchFormat.trimmed(query)
    return (category == .all || self.category == category)
      && (search.isEmpty || (name + " " + detail).localizedStandardContains(search))
  }
}

struct BookingScopePicker: View {
  let document: PortfolioDocument
  @Binding var scope: BookingJournalScope
  @Environment(\.assetVisibility) private var visibility
  @State private var presented = false
  private var choices: [BookingScopeChoice] {
    BookingScopeChoice.choices(in: document, visibility: visibility, retaining: scope)
  }

  var body: some View {
    let selected = choices.first { $0.scope == scope } ?? choices[0]
    Button {
      presented = true
    } label: {
      SelectionFieldLabel(title: selected.name, symbol: selected.symbol, active: scope != .all)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text("Accounts & Portfolios"))
    .accessibilityValue(selected.name + ", " + selected.detail)
    .help(selected.name)
    .popover(isPresented: $presented, arrowEdge: .bottom) {
      BookingScopeMenu(document: document, scope: $scope, onSelect: { presented = false })
    }
  }
}

/// The real popover content, also embedded by deterministic screenshot scenes.
package struct BookingScopeMenu: View {
  package let document: PortfolioDocument
  @Binding package var scope: BookingJournalScope
  package let onSelect: () -> Void
  @Environment(\.assetVisibility) private var visibility
  @State private var query = ""
  @State private var category = BookingScopeCategory.all
  @FocusState private var searchFocused: Bool
  private var choices: [BookingScopeChoice] {
    BookingScopeChoice.choices(in: document, visibility: visibility, retaining: scope)
  }
  package init(
    document: PortfolioDocument, scope: Binding<BookingJournalScope>,
    onSelect: @escaping () -> Void = {}
  ) {
    self.document = document
    self._scope = scope
    self.onSelect = onSelect
  }
  package var body: some View {
    let matches = choices.filter { $0.matches(query, category: category) }
    let sectionCount = Set(matches.filter { $0.category != .all }.map(\.category)).count
    let listHeight = min(CGFloat(300), max(CGFloat(90), CGFloat(matches.count * 54 + sectionCount * 26)))
    SelectionPopover(
      title: L10n.text("Accounts & Portfolios"), listHeight: listHeight,
      emptyMessage: matches.isEmpty ? L10n.text("No matching accounts or portfolios") : nil
    ) {
      TextField(L10n.text("Search accounts or portfolios …"), text: $query)
        .focused($searchFocused)
        .accessibilityLabel(L10n.text("Search accounts or portfolios …"))
    } filters: {
      Picker(L10n.text("Type"), selection: $category) {
        ForEach(
          BookingScopeCategory.allCases.filter {
            $0 != .groups || !(document.portfolioGroups ?? []).isEmpty
          }
        ) { Text($0.title).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
    } rows: {
      ForEach(BookingScopeCategory.allCases) { section in
        let choices = matches.filter { $0.category == section }
        if !choices.isEmpty {
          if section != .all { SelectionGroupHeading(section.title) }
          ForEach(choices) { choice in
            SelectionOptionRow(title: choice.name, detail: choice.detail, symbol: choice.symbol,
              selected: choice.scope == scope, action: {
                scope = choice.scope
                onSelect()
              }) { EmptyView() }
          }
        }
      }
    } footer: {
      EmptyView()
    }
    .defaultFocus($searchFocused, true)
    .onAppear { DispatchQueue.main.async { searchFocused = true } }
  }
}
