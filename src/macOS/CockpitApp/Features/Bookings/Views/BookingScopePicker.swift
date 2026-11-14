import AppContracts
import AppInterface
import DesktopComponents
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
    (category == .all || self.category == category)
      && (query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || (name + " " + detail).localizedStandardContains(query))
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
      HStack(spacing: 10) {
        Image(systemName: selected.symbol).font(.title3).foregroundStyle(WorkbenchStyle.teal)
        VStack(alignment: .leading, spacing: 2) {
          Text(selected.name).font(.body.weight(.medium)).lineLimit(2)
          Text(selected.detail).font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 12).padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10)
          .strokeBorder(presented ? WorkbenchStyle.teal : WorkbenchStyle.panelBorder)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text("Accounts & Portfolios"))
    .accessibilityValue(selected.name + ", " + selected.detail)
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
    VStack(spacing: 12) {
      TextField(L10n.text("Search accounts or portfolios …"), text: $query)
        .textFieldStyle(.roundedBorder).controlSize(.large).focused($searchFocused)
        .accessibilityLabel(L10n.text("Search accounts or portfolios …"))
      Picker(L10n.text("Type"), selection: $category) {
        ForEach(
          BookingScopeCategory.allCases.filter {
            $0 != .groups || !(document.portfolioGroups ?? []).isEmpty
          }
        ) { Text($0.title).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      let matches = choices.filter { $0.matches(query, category: category) }
      let sectionCount = Set(matches.filter { $0.category != .all }.map(\.category)).count
      let listHeight = min(
        CGFloat(460), max(CGFloat(90), CGFloat(matches.count * 64 + sectionCount * 30)))
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          if matches.isEmpty {
            Text(L10n.text("No matching accounts or portfolios"))
              .foregroundStyle(.secondary).padding(18)
          }
          ForEach(BookingScopeCategory.allCases) { section in
            let rows = matches.filter { $0.category == section }
            if !rows.isEmpty {
              if section != .all {
                Text(section.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                  .padding(.horizontal, 10).padding(.top, 10)
              }
              ForEach(rows) { choice in
                Button {
                  scope = choice.scope
                  onSelect()
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: choice.symbol).font(.title3)
                      .foregroundStyle(WorkbenchStyle.teal)
                      .frame(width: 34, height: 34)
                      .background(
                        WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                      Text(choice.name).font(.body.weight(.medium)).fixedSize(
                        horizontal: false, vertical: true)
                      Text(choice.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "checkmark").foregroundStyle(WorkbenchStyle.teal)
                      .opacity(choice.scope == scope ? 1 : 0)
                  }
                  .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                  .background(
                    WorkbenchStyle.teal.opacity(choice.scope == scope ? 0.10 : 0),
                    in: RoundedRectangle(cornerRadius: 10)
                  )
                  .contentShape(Rectangle())
                }.buttonStyle(.plain)
                  .accessibilityAddTraits(choice.scope == scope ? [.isSelected] : [])
              }
            }
          }
        }
      }.frame(height: listHeight)
    }
    .padding(14).frame(width: 440).background(WorkbenchStyle.panel)
    .defaultFocus($searchFocused, true)
    .onAppear { DispatchQueue.main.async { searchFocused = true } }
  }
}
