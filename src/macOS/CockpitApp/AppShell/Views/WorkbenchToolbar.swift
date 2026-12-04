import AppContracts
import AppInterface
import DesignSystem
import SwiftUI

@MainActor struct WorkbenchToolbar: ToolbarContent {
  @ObservedObject var model: FeatureModel
  @Binding var hidesFinancialValues: Bool
  @Binding var editingValuationDate: Bool
  let destinationTitle: String
  let showsSidebar: Bool
  let showsValuationDate: Bool
  let toggleSidebar: () -> Void
  let search: () -> Void
  let recordTransaction: () -> Void

  @ToolbarContentBuilder var body: some ToolbarContent {
    ToolbarItem(id: "workbench-navigation", placement: .navigation) {
      HStack(spacing: 12) {
        Button(action: toggleSidebar) {
          Image(systemName: "sidebar.left")
            .imageScale(.large)
            .foregroundStyle(.secondary)
            .frame(width: 27, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(L10n.text(showsSidebar ? "Hide Sidebar" : "Show Sidebar"))
        .accessibilityLabel(L10n.text("Sidebar"))
        .accessibilityValue(L10n.text(showsSidebar ? "Visible" : "Hidden"))
        .accessibilityIdentifier("toolbar.sidebar-toggle")
        VStack(alignment: .leading, spacing: 0) {
          Text(model.projectName).font(.subheadline.weight(.semibold))
          Text(destinationTitle)
            .font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(idealWidth: 160, maxWidth: 230, alignment: .leading)
        .accessibilityElement(children: .combine)
      }
    }
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
      ToolbarSpacer(.flexible, placement: .primaryAction)
    }
    #endif
    ToolbarItem(id: "data-freshness", placement: .primaryAction) {
      DataFreshnessControl(model: model)
        .id(model.documentIdentity)
    }
    ToolbarItem(id: "search", placement: .primaryAction) {
      Button(action: search) {
        Label(L10n.text("Search Cockpit Portfolio", key: "Search Cockpit"), systemImage: "magnifyingglass")
      }
      .keyboardShortcut("k", modifiers: [.command])
      .help(L10n.text("Search Cockpit Portfolio (⌘K)", key: "Search Cockpit (⌘K)"))
    }
    ToolbarItem(id: "privacy", placement: .primaryAction) {
      Button { hidesFinancialValues.toggle() } label: {
        Label(financialVisibilityAction, systemImage: hidesFinancialValues ? "eye.slash" : "eye")
      }
      .help(financialVisibilityAction)
      .accessibilityIdentifier("financial-visibility-toggle")
      .guidanceTarget("privacy")
      .accessibilityValue(
        hidesFinancialValues ? FinancialVisibility.hiddenLabel : L10n.text("Values visible"))
    }
    if showsValuationDate {
      ToolbarItem(id: "valuation-date", placement: .primaryAction) {
        Button { editingValuationDate.toggle() } label: {
          Label(L10n.text("Valuation Date"), systemImage: "calendar")
        }
        .help(L10n.text("Valuation date: %@", valuationDateLabel))
        .accessibilityValue(valuationDateLabel)
        .accessibilityIdentifier("toolbar.valuation-date")
        .popover(isPresented: $editingValuationDate, arrowEdge: .bottom) {
          DatePicker(
            L10n.text("Valuation Date"), selection: $model.valuationDate, displayedComponents: .date
          )
          .padding(16)
          .fixedSize()
        }
      }
    }
    ToolbarItem(id: "record-transaction", placement: .primaryAction) {
      Button(action: recordTransaction) {
        Label(L10n.text("Record Transaction"), systemImage: "plus")
      }
      .cockpitProminentButtonStyle()
      .help(L10n.text("Record Transaction"))
      .accessibilityIdentifier("toolbar.record-transaction")
      .disabled(!model.databaseReady || model.isOpeningDatabase
        || (model.document.accounts.isEmpty && model.document.portfolios.isEmpty))
    }
  }

  private var financialVisibilityAction: String {
    hidesFinancialValues ? L10n.text("Show Values") : L10n.text("Hide Values")
  }

  private var valuationDateLabel: String {
    WorkbenchFormat.dayLabel(FeatureModel.day(model.valuationDate))
  }
}
