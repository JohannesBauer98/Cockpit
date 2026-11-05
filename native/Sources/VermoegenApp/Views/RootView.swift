import PortfolioCore
import SwiftUI

struct DocumentStamp: Equatable {
  let identity: UUID
  let revision: Int64

  @MainActor init(_ model: AppModel) {
    identity = model.documentIdentity
    revision = model.documentRevision
  }
}

struct RootView: View {
  @ObservedObject var model: AppModel
  @State private var editor: NativeEditor?
  @State private var focusedSecurity: String?
  @State private var focusedOwner: String?

  var body: some View {
    NavigationSplitView {
      List(
        selection: Binding<AppSection?>(
          get: { model.selection },
          set: { value in
            if let value { model.selection = value }
          })
      ) {
        sidebarSection(
          "Portfolio",
          sections: [
            .overview, .securities, .accounts, .groups, .transactions, .plans, .watchlists,
          ])
        sidebarSection(
          "Analyse", sections: [.performance, .allocation, .trades, .payments, .dashboards])
        sidebarSection("Verwaltung", sections: [.currencies, .transfer, .settings])
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 176, ideal: 205, max: 260)
      .safeAreaInset(edge: .top, spacing: 0) { sidebarBrand }
    } detail: {
      ScrollView {
        VStack(alignment: .leading, spacing: 15) {
          sectionContent
        }
        .id(model.documentIdentity)
        .frame(maxWidth: 1380, alignment: .leading)
        .padding(.horizontal, 25)
        .padding(.top, 21)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .background(WorkbenchStyle.background)
      .toolbar { toolbar }
      .navigationTitle(model.selection.title)
    }
    .navigationSplitViewStyle(.balanced)
    .tint(WorkbenchStyle.teal)
    .environment(\.locale, WorkbenchFormat.locale)
    .onChange(of: model.documentIdentity) { _, _ in
      editor = nil
      focusedSecurity = nil
      focusedOwner = nil
    }
    .sheet(item: $editor) { value in
      NativeEditorSheet(editor: value, model: model)
    }
    .alert(
      "Aktion fehlgeschlagen",
      isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
    ) {
      Button("OK", role: .cancel) { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
    .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
  }

  private var sidebarBrand: some View {
    HStack(spacing: 9) {
      Image(systemName: "square.3.layers.3d")
        .font(.system(size: 19, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 36, height: 36)
        .background(WorkbenchStyle.teal, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text("Vermögen").font(.headline)
        Text("Portfolio Workbench").font(.caption2).foregroundStyle(.secondary)
      }
      Spacer()
    }.padding(.horizontal, 13).padding(.vertical, 9)
  }

  private func sidebarSection(_ name: String, sections: [AppSection]) -> some View {
    Section(name) {
      ForEach(sections) { section in
        Label(section.title, systemImage: section.icon).tag(section)
      }
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .automatic) {
      if [
        .overview, .securities, .accounts, .groups, .performance, .allocation, .trades, .payments,
        .dashboards,
      ]
      .contains(model.selection) {
        DatePicker(
          "Bewertungsstichtag", selection: $model.valuationDate, displayedComponents: .date
        )
        .labelsHidden()
        .help("Bewertungsstichtag")
      }
      if [.overview, .transactions].contains(model.selection) {
        Button {
          editor = .transaction(nil)
        } label: {
          Label("Buchung erfassen", systemImage: "plus")
        }
        .help("Buchung erfassen")
        .disabled(model.document.accounts.isEmpty && model.document.portfolios.isEmpty)
      }
      if model.selection == .securities {
        Button {
          editor = .security(nil)
        } label: {
          Label("Wertpapier hinzufügen", systemImage: "plus")
        }
      }
    }
  }

  private var statusBar: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 7) {
        Circle().fill(WorkbenchStyle.teal).frame(width: 6, height: 6).accessibilityHidden(true)
        Text(model.projectName).fontWeight(.medium).lineLimit(1)
        Spacer(minLength: 8)
        if model.busy { ProgressView().controlSize(.mini) }
        Text(model.status.isEmpty ? "Lokal gespeichert" : model.status).lineLimit(1)
      }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 13).padding(.vertical, 5)
    }.background(.bar)
  }

  @ViewBuilder private var sectionContent: some View {
    switch model.selection {
    case .overview:
      OverviewPage(
        model: model, onSecurity: openSecurity, onImport: { model.selection = .transfer },
        onAllPositions: {
          focusedSecurity = nil
          model.selection = .securities
        })
    case .securities:
      SecuritiesPage(model: model, focusedId: $focusedSecurity, edit: { editor = $0 })
    case .accounts:
      AccountsPage(model: model, edit: { editor = $0 }, openBookings: openBookings)
    case .groups:
      GroupedAccountsPage(model: model, onSecurity: openSecurity, openBookings: openBookings)
    case .transactions:
      BookingPage(model: model, ownerFilter: $focusedOwner, edit: { editor = .transaction($0) })
    case .performance:
      PerformancePage(model: model, onSecurity: openSecurity, edit: { editor = .transaction($0) })
    case .allocation:
      AllocationPage(model: model, onSecurity: openSecurity)
    case .plans:
      PlansPage(model: model)
    case .dashboards:
      DashboardsPage(model: model, onSecurity: openSecurity)
    case .watchlists:
      WatchlistsPage(model: model, onSecurity: openSecurity)
    case .trades:
      TradesPage(model: model, onSecurity: openSecurity)
    case .payments:
      PaymentsPage(model: model, edit: { editor = .transaction($0) }, onSecurity: openSecurity)
    case .currencies:
      CurrenciesPage(model: model)
    case .transfer:
      TransferPage(model: model)
    case .settings:
      SettingsPage(model: model)
    }
  }

  private func openSecurity(_ id: String) {
    focusedSecurity = id
    model.selection = .securities
  }

  private func openBookings(_ id: String) {
    focusedOwner = id
    model.selection = .transactions
  }
}
