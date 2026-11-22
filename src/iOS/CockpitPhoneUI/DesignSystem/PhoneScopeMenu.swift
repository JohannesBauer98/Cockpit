import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

/// The journal and reports use different scope types but present the same searchable picker.
struct PhoneScopeMenu<Scope: Equatable, Trigger: View>: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.phonePreviewSheet) private var previewSheet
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
  var showsGlassPicker = false
  @ViewBuilder let label: (String) -> Trigger
  @State private var showing = false
  @State private var search = ""

  private struct Choice: Identifiable {
    let id: String
    let name: String
    let scope: Scope
  }

  private typealias ScopeSection = (title: String, symbol: String, choices: [Choice])

  private var sections: [ScopeSection] {
    [(L10n.text("Accounts"), "banknote", choices(document.accounts.filter(includesAccount).map {
      Choice(id: $0.id, name: assetStatusLabel($0.name, retired: $0.retired), scope: account($0.id))
    })), (portfolioSection, "briefcase", choices(document.portfolios.filter(includesPortfolio).map {
      Choice(id: $0.id, name: assetStatusLabel($0.name, retired: $0.retired), scope: portfolio($0.id))
    })), (L10n.text("Account Groups"), "square.stack.3d.up", choices((document.portfolioGroups ?? []).map {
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
    sections.lazy.flatMap { $0.choices }.first { $0.scope == selection }?.name ?? allTitle
  }

  var body: some View {
    Button {
      search = ""
      showing = true
    } label: {
      label(title)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .sheet(isPresented: $showing) {
      if showsGlassPicker {
        glassPicker
          #if os(iOS)
          .presentationDetents([.fraction(0.62), .large])
          .presentationDragIndicator(.visible)
          #endif
      } else {
        standardPicker
      }
    }
    .onAppear {
      if showsGlassPicker && previewSheet == .allocationScope { showing = true }
    }
  }

  private var filteredSections: [ScopeSection] {
    let query = WorkbenchFormat.trimmed(search)
    return sections.compactMap { section in
      let matches = section.choices.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
      return matches.isEmpty ? nil : (section.title, section.symbol, matches)
    }
  }

  private var showsAll: Bool {
    let query = WorkbenchFormat.trimmed(search)
    return query.isEmpty || allTitle.localizedStandardContains(query)
  }

  private var searchField: some View {
    PhoneSearchField(title: L10n.text("Search"), prompt: L10n.text("Search"), text: $search,
      rounded: showsGlassPicker)
      .padding(.horizontal, 16).padding(.vertical, 8)
      .accessibilityIdentifier("phone.scope.search")
  }

  private var standardPicker: some View {
    NavigationStack {
      let matching = filteredSections
      VStack(spacing: 0) {
        searchField
        List {
          if showsAll { choice(allTitle, all) }
          ForEach(matching.indices, id: \.self) { index in
            Section(matching[index].title) {
              ForEach(matching[index].choices) { item in choice(item.name, item.scope) }
            }
          }
          if !showsAll && matching.isEmpty { noResults }
        }
        .scrollDismissesKeyboard(.interactively)
      }
      .navigationTitle(L10n.text("Select Scope"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.text("Cancel")) { showing = false }
        }
      }
    }
  }

  private var glassPicker: some View {
    let matching = filteredSections
    return VStack(spacing: 4) {
      PhoneSheetHeader(title: L10n.text("Select Scope"), actionTitle: L10n.text("Cancel")) { showing = false }
      searchField
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          if showsAll {
            PhoneCard { glassChoice(allTitle, all, symbol: "scope") }
          }
          ForEach(matching.indices, id: \.self) { index in
            let section = matching[index]
            VStack(alignment: .leading, spacing: 6) {
              Text(section.title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 6)
              PhoneCard {
                ForEach(section.choices) { item in
                  glassChoice(item.name, item.scope, symbol: section.symbol)
                  if item.id != section.choices.last?.id {
                    Divider().padding(.leading, 38)
                  }
                }
              }
            }
          }
          if !showsAll && matching.isEmpty { noResults }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
      }
      .scrollDismissesKeyboard(.interactively)
    }
    .background(PhoneTheme.canvas(scheme))
  }

  private var noResults: some View {
    Text(L10n.text("No results")).foregroundStyle(.secondary)
  }

  private func choice(_ title: String, _ scope: Scope) -> some View {
    Button { select(scope); showing = false } label: {
      if selection == scope { Label(title, systemImage: "checkmark") }
      else { Text(title) }
    }.accessibilityAddTraits(selection == scope ? .isSelected : [])
  }

  private func glassChoice(_ title: String, _ scope: Scope, symbol: String) -> some View {
    let selected = selection == scope
    let accent = PhoneTheme.accent(scheme)
    return Button { select(scope); showing = false } label: {
      HStack(spacing: 10) {
        Image(systemName: symbol).foregroundStyle(accent).accessibilityHidden(true)
        Text(title).font(.subheadline.weight(selected ? .semibold : .medium))
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        if selected {
          Image(systemName: "checkmark").foregroundStyle(accent).accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 13).padding(.vertical, 6)
      .frame(minHeight: 46)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .background {
      if selected {
        RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner).fill(accent.opacity(0.09))
          .allowsHitTesting(false)
      }
    }
  }
}

struct PhoneReportScopeMenu: View {
  enum Appearance {
    case field, glass(compact: Bool), toolbar, setting
  }

  @Environment(\.assetVisibility) private var visibility
  @Environment(\.colorScheme) private var scheme
  let document: PortfolioDocument
  @Binding var selection: ReportScopeSelection
  var appearance = Appearance.field

  private var hasGlassPicker: Bool {
    if case .toolbar = appearance { return true }
    return false
  }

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
      portfolioSection: L10n.text("Portfolios with Reference Accounts"), showsGlassPicker: hasGlassPicker) { title in
        switch appearance {
        case .field:
          SelectionFieldLabel(title: title, symbol: "square.grid.2x2", active: selection != .client, wraps: true)
        case .glass(let compact):
          PhoneCompactLabel(title: title, symbol: "scope", compact: compact, menuChevron: true)
        case .toolbar:
          toolbarLabel(title)
        case .setting:
          PhoneChoiceLabel(title: title)
        }
      }
      .onChange(of: hiddenSelection, initial: true) { _, hidden in
        if hidden { selection = .client }
      }
  }

  private func toolbarLabel(_ title: String) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "square.grid.2x2")
        .foregroundStyle(PhoneTheme.accent(scheme)).accessibilityHidden(true)
      Text(title).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .padding(.horizontal, 12).padding(.vertical, 6)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
  }
}

/// Report scope stays above chart and table controls so it is easy to find on each report.
struct PhoneReportScopeControls: View {
  @EnvironmentObject private var model: PhoneModel
  var accessibilityID = "phone.analysis.scope"
  var appearance = PhoneReportScopeMenu.Appearance.field
  let openSettings: () -> Void

  var body: some View {
    if case .toolbar = appearance {
      PhoneGlassControlPair {
        scopeMenu
      } trailing: {
        settingsButton(grouped: true)
      }
    } else {
      PhoneControlGroup {
        scopeMenu
        settingsButton(grouped: false)
      }
    }
  }

  private var scopeMenu: some View {
    PhoneReportScopeMenu(document: model.document, selection: $model.reportScopeSelection,
      appearance: appearance).accessibilityIdentifier(accessibilityID)
  }

  private func settingsButton(grouped: Bool) -> some View {
    PhoneChartReportSettingsButton(grouped: grouped, action: openSettings)
      .accessibilityIdentifier("phone.analysis.settings")
  }
}

struct PhoneChartReportSettingsButton: View {
  var grouped = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      if grouped {
        PhoneCompactLabel(title: L10n.text("Report settings"), symbol: "gearshape", iconOnly: true,
          usesGlass: false)
      } else {
        ChartControlLabel(L10n.text("Report settings"), symbol: "gearshape", iconOnly: true)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text("Report settings"))
  }
}
