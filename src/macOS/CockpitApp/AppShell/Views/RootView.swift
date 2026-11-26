import AppContracts
import AppInterface
import DesignSystem
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureBookings
import FeatureCurrencies
import FeatureDashboards
import FeatureImports
import FeaturePayments
import FeaturePlanning
import FeatureRealEstate
import FeatureSecurities
import FeatureSettings
import PortfolioCore
import SwiftUI

private struct OpenBookingImportKey: FocusedValueKey {
  typealias Value = () -> Void
}

extension FocusedValues {
  var openBookingImport: (() -> Void)? {
    get { self[OpenBookingImportKey.self] }
    set { self[OpenBookingImportKey.self] = newValue }
  }
}

struct RootView: View {
  private enum Workspace: String {
    case portfolio, combined, realEstate

    var title: String {
      switch self {
      case .portfolio: L10n.text("Securities & accounts")
      case .combined: L10n.text("Combined overview")
      case .realEstate: L10n.text("Real estate")
      }
    }
  }

  @ObservedObject var model: FeatureModel
  @Binding var hidesFinancialValues: Bool
  @State private var estateGapObject: UUID?
  @State private var estateGapKind: RealEstateKind?
  @State private var opensClassifications = false
  private let showsEmptyWorkbench: Bool
  private let screenshotQuoteWarnings: Bool
  private let previewWritePhase: PortfolioWritePhase?
  @State private var editor: NativeEditorPresentation?
  @State private var focusedSecurity: String?
  @State private var ledgerDetail: LedgerDetailTarget?
  @State private var contextualImport: BookingImportLaunch?
  @State private var bookingImport: BookingImportPresentation?
  @State private var bookingScope = BookingJournalScope.all
  @State private var bookingType = ""
  @State private var searching = false
  @State private var editingValuationDate = false
  @State private var searchDestination: WorkbenchSearchDestination?
  @ObservedObject private var sidebarPreferences: SidebarPreferences
  @State private var sidebarDraft: SidebarLayout?
  @State private var sidebarDraftRevision = 0
  @State private var sidebarConflict = false
  @State private var showsSidebar: Bool
  @State private var workspace: Workspace
  @State private var estateSection: RealEstateSection
  @State private var estatePlanningTab: RealEstatePlanningTab
  @AppStorage("showsInactiveAssets") private var showsInactiveAssets = false

  private let screenshotAllocationComparison: Bool
  private let screenshotSecuritiesHoldings: Bool
  private let screenshotPaymentsMatrix: Bool
  private let screenshotPerformanceTab: AnalysisTab
  private let screenshotDashboardChartSettings: Bool
  private let screenshotDashboardLibrary: Bool
  private let screenshotTradeSelection: Bool
  private let screenshotPlanPreviewThrough: Date?
  private let screenshotInspectorSelection: String?
  private let screenshotAdditionalSecuritySelection: String?
  private let screenshotQuotePeriod: ReportPeriod
  private let screenshotBookingDateRange: ClosedRange<Date>?
  private let screenshotConversionDate: Date?
  private let screenshotEstateObjectID: UUID?
  private let screenshotEstateEditorKind: RealEstateKind?
  private let screenshotEstateWorkbook: RealEstateProperty?

  private let screenshotEstatePlanningPreview: RealEstatePlanningPreview?

  private struct BookingImportPresentation: Identifiable {
    let project: UUID
    var id: UUID { project }
  }

  init(
    model: FeatureModel, hidesFinancialValues: Binding<Bool>, screenshotSecurity: String? = nil,
    screenshotAllocationComparison: Bool = false, screenshotQuoteWarnings: Bool = false,
    screenshotPaymentsMatrix: Bool = false, screenshotPerformanceTab: AnalysisTab = .returns,
    showsEmptyWorkbench: Bool = false,
    sidebarPreferences: SidebarPreferences, startsEditingSidebar: Bool = false,
    startsWithSidebar: Bool = true,
    screenshotLedgerDetail: LedgerDetailTarget? = nil, screenshotInspectorSelection: String? = nil,
    screenshotAdditionalSecuritySelection: String? = nil,
    screenshotQuotePeriod: ReportPeriod = .year,
    screenshotBookingDateRange: ClosedRange<Date>? = nil,
    screenshotDashboardChartSettings: Bool = false, screenshotDashboardLibrary: Bool = false,
    screenshotTradeSelection: Bool = false, screenshotPlanPreviewThrough: Date? = nil,
    screenshotBookingScope: BookingJournalScope = .all, screenshotConversionDate: Date? = nil,
    screenshotSecuritiesHoldings: Bool = false, previewWritePhase: PortfolioWritePhase? = nil,
    screenshotEstateSection: RealEstateSection? = nil, screenshotCombined: Bool = false,
    screenshotEstateObjectID: UUID? = nil, screenshotEstateEditorKind: RealEstateKind? = nil,
    screenshotEstateWorkbook: RealEstateProperty? = nil, screenshotEstatePlanningTab: RealEstatePlanningTab = .forecast,
    screenshotEstatePlanningPreview: RealEstatePlanningPreview? = nil
  ) {
    self.showsEmptyWorkbench = showsEmptyWorkbench
    self.screenshotAllocationComparison = screenshotAllocationComparison
    self.screenshotSecuritiesHoldings = screenshotSecuritiesHoldings
    self.screenshotPaymentsMatrix = screenshotPaymentsMatrix
    self.screenshotPerformanceTab = screenshotPerformanceTab
    self.screenshotInspectorSelection = screenshotInspectorSelection
    self.screenshotAdditionalSecuritySelection = screenshotAdditionalSecuritySelection
    self.screenshotQuotePeriod = screenshotQuotePeriod
    self.screenshotBookingDateRange = screenshotBookingDateRange
    self.screenshotConversionDate = screenshotConversionDate
    self.screenshotDashboardChartSettings = screenshotDashboardChartSettings
    self.screenshotDashboardLibrary = screenshotDashboardLibrary
    self.screenshotTradeSelection = screenshotTradeSelection
    self.screenshotPlanPreviewThrough = screenshotPlanPreviewThrough
    self.model = model
    self.screenshotQuoteWarnings = screenshotQuoteWarnings
    self.previewWritePhase = previewWritePhase
    self.screenshotEstateObjectID = screenshotEstateObjectID
    self.screenshotEstateEditorKind = screenshotEstateEditorKind
    self.screenshotEstateWorkbook = screenshotEstateWorkbook
    self.screenshotEstatePlanningPreview = screenshotEstatePlanningPreview
    _hidesFinancialValues = hidesFinancialValues
    _focusedSecurity = State(initialValue: screenshotSecurity)
    _ledgerDetail = State(initialValue: screenshotLedgerDetail)
    _bookingScope = State(initialValue: screenshotBookingScope)
    self.sidebarPreferences = sidebarPreferences
    _sidebarDraft = State(initialValue: startsEditingSidebar ? sidebarPreferences.layout : nil)
    _showsSidebar = State(initialValue: startsWithSidebar || startsEditingSidebar)
    _workspace = State(initialValue: screenshotCombined ? .combined : screenshotEstateSection == nil ? .portfolio : .realEstate)
    _estateSection = State(initialValue: screenshotEstateSection ?? .inventory)
    _estatePlanningTab = State(initialValue: screenshotEstatePlanningTab)
  }

  private var assetVisibility: AssetVisibility { showsInactiveAssets ? .all : .active }

  var body: some View {
    Group {
      if model.databaseReady || showsEmptyWorkbench {
        workbench
      } else {
        PortfolioSelectionPage(model: model)
      }
    }
    .tint(WorkbenchStyle.accent)
    .accentColor(WorkbenchStyle.accent)
    .environment(\.locale, AppLanguage.current.locale)
    .background {
      PortfolioUndoShortcuts(model: model)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
    .onChange(of: model.documentIdentity) { _, _ in
      editor = nil
      focusedSecurity = nil
      ledgerDetail = nil
      contextualImport = nil
      bookingImport = nil
      bookingScope = .all
      bookingType = ""
      searchDestination = nil
      searching = false
      editingValuationDate = false
      sidebarDraft = nil
    }
    .onChange(of: model.databaseReady) { _, ready in
      if !ready {
        editor = nil
        ledgerDetail = nil
        contextualImport = nil
        bookingImport = nil
        searchDestination = nil
        searching = false
      }
    }
    .onChange(of: ledgerDetail?.resolve(in: model.document) != nil) { _, exists in
      if !exists { ledgerDetail = nil }
    }
    .onChange(of: model.selection) { _, section in
      if section != .transfer { contextualImport = nil }
      workspace = .portfolio
    }
    .onChange(of: assetVisibility) { _, current in
      if let focusedSecurity,
        let security = model.document.securities.first(where: { $0.id == focusedSecurity }),
        !current.includes(retired: security.retired)
      {
        self.focusedSecurity = nil
      }
      if let owner = ledgerDetail?.resolve(in: model.document) {
        let retired =
          switch owner {
          case .account(let account): account.retired
          case .portfolio(let portfolio): portfolio.retired
          }
        if !current.includes(retired: retired) { ledgerDetail = nil }
      }
    }
    .sheet(item: $editor) { value in
      NativeEditorSheet(presentation: value, model: model)
    }
    .sheet(item: $bookingImport) { value in
      BookingImportPanel(model: model, kind: .pdf, project: value.project) {
        bookingImport = nil
      }
    }
    .sheet(isPresented: $searching, onDismiss: finishSearch) {
      WorkbenchSearchSheet(
        document: model.document, stamp: DocumentStamp(model), sections: searchSections
      ) { destination in
        searchDestination = destination
        searching = false
      }
      .id(hidesFinancialValues)
    }
    .alert(
      L10n.text("Action Failed"),
      isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
    ) {
      Button("OK", role: .cancel) { model.error = nil }
    } message: {
      Text(hidesFinancialValues ? FinancialVisibility.hiddenLabel : model.error ?? "")
    }
    .alert(L10n.text("The sidebar layout has changed."), isPresented: $sidebarConflict) {
      Button(L10n.text("Reload Layout")) {
        sidebarDraft = sidebarPreferences.layout
        sidebarDraftRevision = sidebarPreferences.revision
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(L10n.text("Reload the saved layout before making more changes."))
    }
    .environment(\.assetVisibility, assetVisibility)
    .environment(\.hidesFinancialValues, hidesFinancialValues)
    .focusedSceneValue(\.openBookingImport, bookingImportAction)
  }

  private var bookingImportAction: (() -> Void)? {
    guard model.databaseReady, !model.isOpeningDatabase, bookingImport == nil, editor == nil, !searching
    else { return nil }
    return { bookingImport = BookingImportPresentation(project: model.documentIdentity) }
  }

  private var workbench: some View {
    VStack(spacing: 0) {
      WorkbenchSplit(
        showsSidebar: showsSidebar, sidebarWidth: sidebarWidth, resizeSidebar: setSidebarWidth
      ) {
        sidebar
      } detail: {
        detail
      }
      statusBar
        .fixedSize(horizontal: false, vertical: true)
    }
    .toolbar { toolbar }
    .toolbarBackground(.visible, for: .windowToolbar)
    .focusedSceneValue(\.toggleSidebar, toggleSidebar)
    .focusedSceneValue(\.customizeSidebar, beginSidebarCustomization)
  }

  private var sidebar: some View {
    VStack(spacing: 0) {
      sidebarBrand
        .fixedSize(horizontal: false, vertical: true)
      if sidebarDraft != nil {
        SidebarEditor(
          layout: Binding(
            get: { sidebarDraft ?? sidebarPreferences.layout },
            set: { if sidebarDraft != nil { sidebarDraft = $0 } }
          ),
          cancel: { sidebarDraft = nil }, done: saveSidebarDraft,
          openSettings: { model.selection = .settings })
      } else if workspace == .realEstate {
        estateNavigation
      } else if workspace == .combined {
        VStack(alignment: .leading, spacing: 4) {
          Label(Workspace.combined.title, systemImage: "square.grid.2x2")
            .fontWeight(.semibold)
            .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .background(WorkbenchStyle.teal.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityAddTraits(.isSelected)
          Button(Workspace.portfolio.title, systemImage: "chart.line.uptrend.xyaxis") { workspace = .portfolio }
            .buttonStyle(.plain).padding(.horizontal, 7).frame(height: 28)
          Button(Workspace.realEstate.title, systemImage: "house") { workspace = .realEstate }
            .buttonStyle(.plain).padding(.horizontal, 7).frame(height: 28)
          Spacer(minLength: 0)
        }.padding(.horizontal, 10)
      } else {
        SidebarNavigation(
          selection: $model.selection, layout: sidebarPreferences.layout,
          expand: setSidebarGroupExpanded, customize: beginSidebarCustomization)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(WorkbenchStyle.panel)
  }

  private var estateNavigation: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        VStack(alignment: .leading, spacing: 3) {
          Text(L10n.text("Portfolio")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 6).accessibilityAddTraits(.isHeader)
          Button { workspace = .combined } label: {
            HStack(spacing: 7) {
              Image(systemName: "square.grid.2x2").foregroundStyle(WorkbenchStyle.teal).frame(width: 18)
              Text(Workspace.combined.title)
              Spacer(minLength: 0)
            }.padding(.horizontal, 6).frame(height: 28).contentShape(Rectangle())
          }.buttonStyle(.plain)
          estateNavigationRow(.inventory)
        }
        estateNavigationGroup(L10n.text("Administration"), [.units, .rental, .journal, .documents])
        estateNavigationGroup(L10n.text("Financing and analysis"), [.financing, .construction, .values, .cashFlow, .planning])
      }.padding(.horizontal, 10)
    }
  }

  private func estateNavigationGroup(_ title: String, _ sections: [RealEstateSection]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.horizontal, 6).accessibilityAddTraits(.isHeader)
      ForEach(sections) { section in
        estateNavigationRow(section)
        if section == .planning, estateSection == .planning,
          model.document.realEstate?.contains(where: \.usesNativePlanning) == true {
          estatePlanningNavigation
        }
      }
    }
  }

  private var estatePlanningNavigation: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(RealEstatePlanningTab.allCases, id: \.self) { tab in
        Button {
          estatePlanningTab = tab
        } label: {
          Text(tab.navigationTitle)
            .font(.subheadline.weight(estatePlanningTab == tab ? .semibold : .regular))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .background(WorkbenchStyle.teal.opacity(estatePlanningTab == tab ? 0.18 : 0),
              in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(estatePlanningTab == tab ? [.isSelected] : [])
        .help(tab.title)
      }
    }
    .padding(.leading, 7)
    .overlay(alignment: .leading) {
      Rectangle().fill(WorkbenchStyle.teal.opacity(0.2)).frame(width: 1)
    }
    .padding(.leading, 13)
  }

  private func estateNavigationRow(_ section: RealEstateSection) -> some View {
    Button {
      estateSection = section
    } label: {
      HStack(spacing: 7) {
        Image(systemName: section.icon).foregroundStyle(WorkbenchStyle.teal).frame(width: 18)
        Text(section == .units ? L10n.text("Units") : section.title).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 6).frame(height: 28)
      .fontWeight(estateSection == section ? .semibold : .regular)
      .background(WorkbenchStyle.teal.opacity(estateSection == section ? 0.18 : 0),
        in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(section.title)
    .accessibilityAddTraits(estateSection == section ? [.isSelected] : [])
  }

  private var detail: some View {
    Group {
      if workspace == .portfolio && (model.selection == .watchlists || model.selection == .dashboards
        || (model.selection == .securities && focusedSecurity == nil))
      {
        sectionPage
      } else {
        ScrollView {
          if workspace == .portfolio && model.selection == .trades {
            sectionPage.containerRelativeFrame(.vertical)
          } else {
            sectionPage
          }
        }
      }
    }
    .id(model.selection == .accounts ? ledgerDetail : nil)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .clipped()
    .background(WorkbenchStyle.background)
    .overlay(alignment: .topTrailing) {
      if screenshotQuoteWarnings {
        DataFreshnessDetails(model: model)
          .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 12))
          .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorkbenchStyle.panelBorder))
          .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
          .padding(12)
      }
    }
  }

  private var sectionPage: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      workspaceContent.disabled(!model.databaseReady)
    }
      .id(model.documentIdentity)
      .frame(maxWidth: 1380, alignment: .leading)
      .padding(.horizontal, 26)
      .padding(.top, 24)
      .padding(.bottom, 30)
      .frame(maxWidth: .infinity, alignment: .center)
  }

  private var sidebarBrand: some View {
    HStack(spacing: 10) {
      Image(systemName: "chart.line.uptrend.xyaxis")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 36, height: 36)
        .background(WorkbenchStyle.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text("Cockpit").font(.system(size: 16, weight: .semibold))
        Text(L10n.text("Portfolio Management")).font(.caption).foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .truncationMode(.tail)
      Spacer(minLength: 0)
      Menu {
        Button(Workspace.combined.title, systemImage: "square.grid.2x2") { workspace = .combined }
        Button(Workspace.portfolio.title, systemImage: "chart.line.uptrend.xyaxis") { workspace = .portfolio }
        Button(Workspace.realEstate.title, systemImage: "house") { workspace = .realEstate }
      } label: {
        Image(systemName: "chevron.up.chevron.down")
          .foregroundStyle(WorkbenchStyle.teal)
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .accessibilityLabel(L10n.text("Switch workspace"))
      .help(workspace.title)
    }.padding(.horizontal, 14).padding(.vertical, 10)
  }

  private var sidebarWidth: Double { sidebarDraft?.width ?? sidebarPreferences.layout.width }

  private func toggleSidebar() { showsSidebar.toggle() }

  private func beginSidebarCustomization() {
    workspace = .portfolio
    showsSidebar = true
    guard sidebarDraft == nil else { return }
    sidebarDraftRevision = sidebarPreferences.revision
    sidebarDraft = sidebarPreferences.layout
  }

  private func saveSidebarDraft() {
    guard let draft = sidebarDraft else { return }
    do {
      guard try sidebarPreferences.save(draft, revision: sidebarDraftRevision) else {
        sidebarConflict = true
        return
      }
      if !sidebarPreferences.layout.isVisible(model.selection) {
        model.selection = sidebarPreferences.layout.firstVisibleSection
      }
      sidebarDraft = nil
    } catch {
      model.error = L10n.text("Could not save the sidebar layout.")
    }
  }

  private func setSidebarGroupExpanded(_ id: String, _ expanded: Bool) {
    var layout = sidebarPreferences.layout
    layout.setExpanded(expanded, groupID: id)
    saveSidebarPreference(layout)
  }

  private func setSidebarWidth(_ width: Double) {
    if sidebarDraft != nil {
      sidebarDraft?.width = width
    } else {
      var layout = sidebarPreferences.layout
      layout.width = width
      saveSidebarPreference(layout)
    }
  }

  private func saveSidebarPreference(_ layout: SidebarLayout) {
    do { try sidebarPreferences.save(layout) }
    catch { model.error = L10n.text("Could not save the sidebar layout.") }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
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
          Text(workspace == .realEstate ? estateSection.title
            : workspace == .combined ? workspace.title : model.selection.title)
            .font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
          .frame(idealWidth: 160, maxWidth: 230, alignment: .leading)
        .accessibilityElement(children: .combine)
      }
    }
    if #available(macOS 26.0, *) {
      ToolbarSpacer(.flexible, placement: .primaryAction)
    }
    ToolbarItem(id: "data-freshness", placement: .primaryAction) {
      DataFreshnessControl(model: model)
        .id(model.documentIdentity)
    }
    ToolbarItem(id: "search", placement: .primaryAction) {
      Button { searching = true } label: {
        Label(L10n.text("Search Cockpit"), systemImage: "magnifyingglass")
      }
      .keyboardShortcut("k", modifiers: [.command])
      .help(L10n.text("Search Cockpit (⌘K)"))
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
      Button { createBooking(BookingContext()) } label: {
        Label(L10n.text("Record Transaction"), systemImage: "plus")
      }
      .help(L10n.text("Record Transaction"))
      .accessibilityIdentifier("toolbar.record-transaction")
      .disabled(!model.databaseReady || model.isOpeningDatabase
        || (model.document.accounts.isEmpty && model.document.portfolios.isEmpty))
    }
  }

  private var financialVisibilityAction: String {
    hidesFinancialValues ? L10n.text("Show Values") : L10n.text("Hide Values")
  }

  private var showsValuationDate: Bool {
    if workspace != .portfolio { return true }
    return [.overview, .securities, .accounts, .groups, .performance, .allocation, .trades, .payments,
      .dashboards].contains(model.selection)
  }

  private var valuationDateLabel: String {
    WorkbenchFormat.dayLabel(FeatureModel.day(model.valuationDate))
  }

  private var statusBar: some View {
    let writePhase = previewWritePhase ?? model.portfolioWritePhase
    return VStack(spacing: 0) {
      Divider()
      HStack(spacing: 7) {
        Circle().fill(model.databaseReady ? WorkbenchStyle.teal : Color.secondary)
          .frame(width: 6, height: 6).accessibilityHidden(true)
        Text(model.databaseReady ? model.projectName : L10n.text("No database open"))
          .fontWeight(.medium).lineLimit(1)
        Spacer(minLength: 8)
        if let phase = writePhase {
          HStack(spacing: 5) {
            ProgressView().controlSize(.mini).accessibilityHidden(true)
            Text(phase.detail).lineLimit(1)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(phase.title)
          .accessibilityValue(phase.detail)
          .accessibilityIdentifier("mac.portfolio.write-status")
        } else if model.quoteUpdating {
          ProgressView().controlSize(.mini)
          Text(L10n.text("Fetching quotes"))
        } else if model.busy { ProgressView().controlSize(.mini) }
        if model.databaseReady {
          if let linkedStatus = model.linkedFileStatus, writePhase == nil {
            Label(linkedStatus, systemImage: "icloud").lineLimit(1)
            if model.canRetryLinkedWrite {
              Button(L10n.text("Retry saving to linked file")) { model.retryLinkedWrite() }
                .controlSize(.mini)
            }
          }
          if hidesFinancialValues {
            Text(FinancialVisibility.hiddenLabel).lineLimit(1)
          } else if model.linkedFileStatus == nil, writePhase == nil {
            Text(model.status.isEmpty ? L10n.text("Saved locally") : model.status).lineLimit(1)
          }
        }
      }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 13).padding(.vertical, 5)
    }.background(.bar).guidanceTarget("files")
  }

  @ViewBuilder private var workspaceContent: some View {
    switch workspace {
    case .portfolio:
      sectionContent
    case .combined:
      EstateCombinedOverview(document: model.document, day: WorkbenchFormat.iso(model.valuationDate),
        revision: model.documentRevision, openProperties: {
          estateGapObject = nil
          estateGapKind = nil
          estateSection = .inventory
          workspace = .realEstate
        }, openPortfolio: {
          focusedSecurity = nil
          ledgerDetail = nil
          model.selection = .overview
          workspace = .portfolio
        }, openGap: openValuationGap, openAllocation: {
          opensClassifications = true
          model.selection = .allocation
          workspace = .portfolio
        })
    case .realEstate:
      RealEstateWorkbench(access: model, document: model.document, section: estateSection,
        date: model.valuationDate, planningTab: $estatePlanningTab, selectSection: { estateSection = $0 },
        initialObjectID: screenshotEstateObjectID ?? estateGapObject,
        initialEditorKind: screenshotEstateEditorKind ?? estateGapKind,
        initialWorkbook: screenshotEstateWorkbook,
        planningPreview: screenshotEstatePlanningPreview,
        consumeInitialEditor: {
          estateGapObject = nil
          estateGapKind = nil
        })
    }
  }

  @ViewBuilder private var sectionContent: some View {
    switch model.selection {
    case .overview:
      OverviewPage(
        model: model, onSecurity: openSecurity, onImport: openGeneralImport,
        onFirstBooking: openFirstBooking, onAddPortfolio: { presentEditor(.portfolio(nil)) },
        onAllPositions: {
          focusedSecurity = nil
          model.selection = .securities
        },
        onAllocation: { model.selection = .allocation })
    case .securities:
      SecuritiesPage(model: model, focusedId: $focusedSecurity, edit: presentEditor,
        initialSelection: Set([screenshotInspectorSelection, screenshotAdditionalSecuritySelection].compactMap { $0 }),
        initialQuotePeriod: screenshotQuotePeriod, startsWithHoldings: screenshotSecuritiesHoldings)
    case .accounts:
      if let owner = ledgerDetail?.resolve(in: model.document) {
        LedgerDetailPage(
          model: model, owner: owner, back: { ledgerDetail = nil },
          onSecurity: openSecurity, openAccount: openLedgerDetail, openBookings: openBookings,
          importBookings: openContextImport, edit: presentEditor)
      } else {
        AccountsPage(
          model: model, edit: presentEditor, openDetail: openLedgerDetail,
          openBookings: openBookings)
      }
    case .groups:
      GroupedAccountsPage(model: model, onSecurity: openSecurity, openBookings: openBookings)
    case .transactions:
      BookingPage(
        model: model, scope: $bookingScope, type: $bookingType,
        create: createBooking, edit: editBooking, openDetail: openLedgerDetail,
        duplicate: openBookingCopy, onFirstBooking: openFirstBooking, onImport: openGeneralImport,
        initialSelection: Set(screenshotInspectorSelection.map { [$0] } ?? []),
        initialDateRange: screenshotBookingDateRange)
    case .performance:
      PerformancePage(model: model, onSecurity: openSecurity, edit: editBooking,
        initialTab: screenshotPerformanceTab)
    case .allocation:
      AllocationPage(
        model: model, onSecurity: openSecurity,
        showsClassifications: screenshotAllocationComparison || opensClassifications)
    case .plans:
      PlansPage(
        model: model, initialSelection: screenshotInspectorSelection,
        initialPreviewThrough: screenshotPlanPreviewThrough)
    case .dashboards:
      DashboardsPage(model: model, onSecurity: openSecurity,
        startsEditingChart: screenshotDashboardChartSettings, startsInLibrary: screenshotDashboardLibrary)
    case .watchlists:
      WatchlistsPage(model: model, onSecurity: openSecurity)
    case .trades:
      TradesPage(model: model, onSecurity: openSecurity, startsWithSelection: screenshotTradeSelection)
    case .payments:
      PaymentsPage(
        model: model, edit: editBooking, onSecurity: openSecurity,
        showsMatrix: screenshotPaymentsMatrix)
    case .currencies:
      CurrenciesPage(model: model,
        initialTab: screenshotConversionDate == nil ? .history : .converter,
        initialConversionDate: screenshotConversionDate)
    case .transfer:
      if let launch = contextualImport {
        ContextualBookingImportPage(
          model: model, launch: launch, back: { closeContextImport(launch) },
          openGeneralImport: openGeneralImport)
      } else {
        TransferPage(model: model)
      }
    case .settings:
      SettingsPage(
        model: model, showsInactiveAssets: $showsInactiveAssets,
        customizeSidebar: beginSidebarCustomization)
    }
  }

  private func openSecurity(_ id: String) {
    focusedSecurity = id
    model.selection = .securities
  }

  private func openValuationGap(_ gap: CombinedWealth.Gap) {
    if let date = WorkbenchFormat.day(gap.day) { model.valuationDate = date }
    if gap.kind == .exchangeRate {
      model.selection = .currencies
      workspace = .portfolio
      return
    }
    switch gap.target {
    case .property(let id, let loan):
      estateGapObject = id
      let hasLoan = model.document.realEstate?.first(where: { $0.id == id })?.entries
        .contains { $0.kind == .loan } ?? false
      estateGapKind = loan ? (hasLoan ? .balance : .loan) : .valuation
      estateSection = loan ? .financing : .values
      workspace = .realEstate
    case .security(let id):
      openSecurity(id)
      workspace = .portfolio
    case .account(let id):
      openLedgerDetail(.account(id))
      workspace = .portfolio
    case .portfolio:
      model.selection = .overview
      workspace = .portfolio
    }
  }

  private func openBookings(_ target: LedgerDetailTarget) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    bookingScope = .owner(target)
    bookingType = ""
    model.selection = .transactions
  }

  private func openLedgerDetail(_ target: LedgerDetailTarget) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    ledgerDetail = target
    model.selection = .accounts
  }

  private func openContextImport(_ target: LedgerDetailTarget, format: LedgerImportFormat) {
    guard model.databaseReady, target.resolve(in: model.document) != nil else { return }
    contextualImport = BookingImportLaunch(
      project: model.documentIdentity, target: target, format: format)
    model.selection = .transfer
  }

  private func closeContextImport(_ launch: BookingImportLaunch) {
    guard contextualImport?.id == launch.id else { return }
    contextualImport = nil
    guard model.databaseReady, model.documentIdentity == launch.project else { return }
    ledgerDetail = launch.target.resolve(in: model.document) == nil ? nil : launch.target
    model.selection = .accounts
  }

  private func openGeneralImport() {
    contextualImport = nil
    model.selection = .transfer
  }

  private func openFirstBooking() {
    switch FirstBookingAction(model.document) {
    case .addAccount: presentEditor(.account(nil))
    case .recordDeposit: createBooking(BookingContext(type: "DEPOSIT"))
    case nil: break
    }
  }

  private func presentEditor(_ value: NativeEditor) {
    guard model.databaseReady else { return }
    guard value.hasCurrentTarget(in: model.document) else {
      model.error = L10n.text("The entry has changed. Select it again.")
      return
    }
    editor = NativeEditorPresentation(value, model: model)
  }

  private func createBooking(_ context: BookingContext) {
    presentEditor(.transaction(nil, context: context))
  }

  private func editBooking(_ row: PortfolioCore.Transaction) {
    presentEditor(.transaction(editableTransaction(row, in: model.document)))
  }

  private func openBookingCopy(_ id: String, stamp: DocumentStamp) {
    guard model.databaseReady, stamp == DocumentStamp(model),
      let draft = BookingCopyDraft(sourceId: id, document: model.document, stamp: stamp)
    else {
      model.error = L10n.text("The transaction has changed. Select it again.")
      return
    }
    presentEditor(.bookingCopy(draft))
  }

  private var searchSections: [WorkbenchSearchSection] {
    AppSection.allCases.map { WorkbenchSearchSection($0, title: $0.title) }
  }

  private func finishSearch() {
    let destination = searchDestination
    searchDestination = nil
    guard model.databaseReady, let destination else { return }
    switch destination {
    case .section(let key):
      guard let section = AppSection(rawValue: key) else { return }
      if section == .securities { focusedSecurity = nil }
      if section == .accounts { ledgerDetail = nil }
      if section == .transfer { contextualImport = nil }
      if section == .transactions {
        bookingScope = .all
        bookingType = ""
      }
      model.selection = section
    case .security(let id):
      openSecurity(id)
    case .account(let id):
      openLedgerDetail(.account(id))
    case .portfolio(let id):
      openLedgerDetail(.portfolio(id))
    case .transaction(let id):
      guard let row = model.document.transactions.first(where: { $0.id == id }) else { return }
      if let target = LedgerDetailTarget(row) { openBookings(target) }
      editBooking(row)
    }
  }
}
