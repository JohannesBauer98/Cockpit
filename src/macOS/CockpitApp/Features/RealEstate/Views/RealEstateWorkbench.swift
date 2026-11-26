import AppCharts
import AppContracts
import AppKit
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

package struct RealEstateWorkbench: View {
  let access: any DocumentEditing
  let document: PortfolioDocument
  let section: RealEstateSection
  let date: Date
  let initialEditorKind: RealEstateKind?
  let initialWorkbook: RealEstateProperty?
  let planningPreview: RealEstatePlanningPreview?
  @Binding var planningTab: RealEstatePlanningTab
  let consumeInitialEditor: () -> Void
  let selectSection: (RealEstateSection) -> Void
  @State private var objectID: UUID?
  @State private var filter = "all"
  @State private var search = ""
  @State private var category: String?
  @State private var chartPeriod: ReportPeriod = .year
  @State private var chartDates: ClosedRange<Date>?
  @StateObject private var inventoryReport = EstateReportLoader<EstateReportKey, EstateInventoryReport>()
  @StateObject private var holdingsHistoryReport = EstateReportLoader<EstateReportKey, RealEstateHoldingsHistory>()
  @StateObject private var propertyReport = EstateReportLoader<EstateReportKey, EstatePropertyReport>()
  @State private var choosingAssignment = false
  @State private var editor: Editor?
  @State private var deletion: PendingDeletion?
  @State private var reading = false
  @State private var importTask: Task<Void, Never>?
  @Environment(\.hidesFinancialValues) private var hidden

  private struct PendingDeletion {
    let propertyID: UUID
    let entry: RealEstateEntry
    let stamp: DocumentStamp
  }

  private struct Editor: Identifiable {
    let id = UUID()
    let property: RealEstateProperty
    let stamp: DocumentStamp
    let target: Target
    enum Target {
      case property, record(RealEstateEntry, confirmingLoan: Bool = false)
      case moveOut(RealEstateEntry), workbook(UUID?), debtSource(RealEstateEntry, EstateWorkbookDebtChoice)
      case activation, workbookActual
    }
  }

  package init(access: any DocumentEditing, document: PortfolioDocument, section: RealEstateSection,
    date: Date, planningTab: Binding<RealEstatePlanningTab>,
    selectSection: @escaping (RealEstateSection) -> Void,
    initialObjectID: UUID? = nil, initialEditorKind: RealEstateKind? = nil,
    initialWorkbook: RealEstateProperty? = nil, planningPreview: RealEstatePlanningPreview? = nil,
    consumeInitialEditor: @escaping () -> Void = {}
  ) {
    self.access = access
    self.document = document
    self.section = section
    self.date = date
    self.selectSection = selectSection
    self.initialEditorKind = initialEditorKind
    self.initialWorkbook = initialWorkbook
    self.planningPreview = planningPreview
    _planningTab = planningTab
    self.consumeInitialEditor = consumeInitialEditor
    _objectID = State(initialValue: initialObjectID)
  }

  private var properties: [RealEstateProperty] { document.realEstate ?? [] }
  private var selected: RealEstateProperty? { properties.first { $0.id == objectID } }
  private var showsNativePlanning: Bool {
    guard section == .planning else { return false }
    return selected?.usesNativePlanning ?? (properties.count == 1 && properties.first?.usesNativePlanning == true)
  }

  private var day: String { WorkbenchFormat.iso(date) }
  private var stamp: DocumentStamp { DocumentStamp(access) }

  package var body: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if !showsNativePlanning { header }
      if section == .inventory {
        if let selected {
          EstatePropertyDetail(property: selected, document: document,
            key: EstateReportKey(document: stamp, day: day, propertyID: selected.id), snapshot: propertyReport,
            history: holdingsHistoryReport, back: { objectID = nil },
            editRecord: { editRecord(EstateRecord(owner: selected, entry: $0)) }, selectSection: selectSection,
            openWorkbookActual: { open(selected, .workbookActual) })
        } else {
          EstateInventory(document: document, stamp: stamp, date: date, search: $search, filter: $filter,
            category: $category, chartPeriod: $chartPeriod, chartDates: $chartDates, snapshot: inventoryReport,
            history: holdingsHistoryReport, open: { objectID = $0 }, actions: { AnyView(propertyActions($0)) })
        }
      } else {
        EstateRecordsPage(section: section, properties: properties, document: document, stamp: stamp, date: date,
          objectID: $objectID, open: editRecord, add: add, moveOut: moveOut, remove: requestRemoval,
          openFile: openFile, switchPage: selectSection, activateUnit: activateUnit,
          confirmBalance: confirmBalance, confirmDrawdown: confirmDrawdown, createLease: createLease,
          chooseDebtSource: chooseDebtSource,
          savePlanning: savePlanning, planningPreview: planningPreview, planningTab: $planningTab).id(section)
      }
    }
    .onChange(of: document.realEstate?.map(\.id)) { _, ids in
      if let objectID, !(ids ?? []).contains(objectID) { self.objectID = nil }
    }
    .onChange(of: hidden) { _, isHidden in
      if isHidden { search = ""; choosingAssignment = false }
    }
    .onAppear {
      if let initialEditorKind, let selected {
        if initialEditorKind == .acquisition, selected.status == .planning {
          open(selected, .activation)
        } else if initialEditorKind == .expense, selected.sourceSheets?.contains(where: { $0.id.hasSuffix("-Ist") }) == true {
          open(selected, .workbookActual)
        } else if initialEditorKind == .annualPlan, let row = selected.entries.first(where: {
          EstateWorkbookDebtChoice.archived(for: $0, in: selected)?.source(for: $0) == .unresolved
        }) {
          chooseDebtSource(EstateRecord(owner: selected, entry: row))
        } else if initialEditorKind == .balance {
          let loans = selected.entries.filter { $0.kind == .loan && $0.day <= day }
          if loans.count == 1, let loan = loans.first {
            confirmBalance(EstateRecord(owner: selected, entry: loan))
          } else {
            add(initialEditorKind, to: selected, related: nil)
          }
        } else {
          add(initialEditorKind, to: selected, related: nil)
        }
        consumeInitialEditor()
      }
      if let initialWorkbook { open(initialWorkbook, .workbook(objectID)) }
    }
    .sheet(item: $editor) { edit in
      switch edit.target {
      case .property:
        PropertyEditor(property: edit.property, new: !properties.contains { $0.id == edit.property.id },
          hasHistory: !edit.property.entries.isEmpty) { property in
          if try await persist(property, stamp: edit.stamp) {
            objectID = property.id
            return true
          }
          return false
        }
      case .record(let row, let confirmingLoan):
        let new = !edit.property.entries.contains { $0.id == row.id }
        EstateEntryEditor(entry: row, property: edit.property, document: document, reportStamp: stamp, isNew: new,
          confirmingLoan: confirmingLoan, saveBatch: { rows in
            var property = edit.property
            for row in rows {
              if let index = property.entries.firstIndex(where: { $0.id == row.id }) {
                property.entries[index] = row
              } else { property.entries.append(row) }
            }
            return try await persist(property, stamp: edit.stamp)
          }) { row, another in
          var property = edit.property
          var row = row
          if row.kind == .acquisition {
            property.constructionCompletionDay = row.values.removeValue(forKey: "completion")
            if let next = property.constructionCompletionDay, let prior = edit.property.plannedConstructionEnd {
              for i in property.entries.indices where property.entries[i].kind == .rentPlan &&
                property.entries[i].day == prior && property.entries[i].values["workbookKey"] == "rent" {
                property.entries[i].day = next
              }
            }
          }
          if let index = property.entries.firstIndex(where: { $0.id == row.id }) {
            property.entries[index] = row
          } else { property.entries.append(row) }
          if row.kind == .sale && !row.planned { property.status = .sold }
          let saved = try await persist(property, stamp: edit.stamp)
          if saved && another && access.documentIdentity == edit.stamp.identity,
            let current = access.document.realEstate?.first(where: { $0.id == property.id }) {
            add(row.kind, to: current, related: row.relatedID)
          }
          return saved
        }.id(edit.id)
      case .moveOut(let lease):
        EstateMoveOutEditor(property: edit.property, lease: lease, date: date) { end, vacancy in
          var property = edit.property
          guard let index = property.entries.firstIndex(where: { $0.id == lease.id }) else { return false }
          property.entries[index].values["until"] = WorkbenchFormat.iso(end)
          if vacancy, let unit = lease.relatedID,
            let next = WorkbenchFormat.calendar.date(byAdding: .day, value: 1, to: end) {
            property.entries.append(RealEstateEntry(kind: .vacancy, name: L10n.text("Vacancy"),
              day: WorkbenchFormat.iso(next), relatedID: unit))
          }
          return try await persist(property, stamp: edit.stamp)
        }
      case .workbook(let target):
        EstateWorkbookReview(property: edit.property, properties: properties, initialTarget: target) { property in
          if try await persist(property, stamp: edit.stamp) {
            objectID = property.id
            planningTab = .forecast
            selectSection(.planning)
            return true
          }
          return false
        }
      case .debtSource(let row, let choice):
        EstateDebtSourceEditor(entry: row, choice: choice, property: edit.property) { updated in
          var property = edit.property
          guard let index = property.entries.firstIndex(where: { $0.id == updated.id }) else { return false }
          property.entries[index] = updated
          return try await persist(property, stamp: edit.stamp)
        }
      case .activation:
        EstateActivationSheet(draft: EstateActivation(property: edit.property, day: min(day, WorkbenchFormat.iso(.now))),
          document: document) { property in
          try await persist(property, stamp: edit.stamp)
        }
      case .workbookActual:
        EstateWorkbookActualSheet(property: edit.property, day: day) { row in
          var property = edit.property
          property.entries.append(try RealEstateStore.normalize(row, in: property, document: document))
          let saved = try await persist(property, stamp: edit.stamp)
          if saved { selectSection(.journal) }
          return saved
        }
      }
    }
    .confirmationDialog(L10n.text("Remove this property record?"), isPresented: Binding(
      get: { deletion != nil }, set: { if !$0 { deletion = nil } }
    ), titleVisibility: .visible, presenting: deletion) { pending in
      Button(L10n.text("Remove"), role: .destructive) { remove(pending) }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(L10n.text("Any linked bank transaction remains in the account journal."))
    }
    .onDisappear { importTask?.cancel() }
  }

  private var header: some View {
    PageTitle(title: selected.flatMap { section == .inventory ? $0.name : nil } ?? section.title,
      subtitle: selected.map { section == .inventory
        ? [$0.status.title, $0.category, WorkbenchFormat.dayLabel(day)].filter { !$0.isEmpty }.joined(separator: " · ")
        : WorkbenchFormat.dayLabel(day)
      } ?? WorkbenchFormat.dayLabel(day)) {
      HStack {
        if section == .inventory && selected == nil {
          if reading { ProgressView().controlSize(.small) }
          Button(L10n.text("Import Excel…")) { chooseWorkbook(for: nil) }.disabled(hidden || reading)
          Button(L10n.text("Add property"), systemImage: "plus") {
            open(RealEstateProperty(name: "", currency: document.baseCurrency), .property)
          }.cockpitProminentButtonStyle().disabled(hidden)
        } else {
          if section == .inventory, let selected {
            if reading { ProgressView().controlSize(.small) }
            Button(L10n.text("Update from Excel…")) { chooseWorkbook(for: selected.id) }
              .disabled(hidden || reading)
            Button(L10n.text("Edit property")) { open(selected, .property) }.disabled(hidden)
            if selected.status == .planning {
              Button(L10n.text("Add to property holdings")) { open(selected, .activation) }
                .cockpitProminentButtonStyle().disabled(hidden)
            }
          }
          if section == .journal {
            Button(L10n.text("Link existing payment")) { choosingAssignment = true }
              .disabled(hidden || unassignedPayments.isEmpty)
              .popover(isPresented: $choosingAssignment, arrowEdge: .bottom) { assignmentPicker }
          }
          if !section.kinds.isEmpty { addMenu }
        }
      }
    }
  }

  private var addMenu: some View {
    Menu {
      ForEach(section.kinds, id: \.self) { kind in
        if let owner = selected ?? (properties.count == 1 ? properties.first : nil) {
          Button(kind.addTitle) { add(kind, to: owner, related: nil) }
        } else {
          Menu(kind.addTitle) {
            ForEach(properties) { owner in Button(owner.name) { add(kind, to: owner, related: nil) } }
          }
        }
      }
    } label: {
      Label(section == .journal ? L10n.text("Record Transaction") : L10n.text("Add record"), systemImage: "plus")
    }
    .cockpitProminentButtonStyle()
    .disabled(hidden || properties.isEmpty)
  }

  private var unassignedPayments: [EstateRecord] {
    properties.filter { objectID == nil || $0.id == objectID }.flatMap { property in
      property.entries.filter { !$0.planned && $0.kind.isCashFlow && $0.transactionID == nil }
        .map { EstateRecord(owner: property, entry: $0) }
    }.sorted { $0.entry.day > $1.entry.day }
  }

  private var assignmentPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.text("Select a property payment")).font(.headline)
      ScrollView {
        LazyVStack(alignment: .leading) {
          ForEach(unassignedPayments) { row in
            Button {
              choosingAssignment = false
              editRecord(row)
            } label: {
              HStack {
                Text(row.owner.name + " · " + row.entry.name)
                Spacer()
                FinancialValue(estateMoney(row.entry.cashAmount, row.owner.currency))
              }
            }.buttonStyle(.plain)
          }
        }
      }.frame(maxHeight: 220)
    }.padding(14).frame(width: 380)
  }

  private func propertyActions(_ property: RealEstateProperty) -> some View {
    Menu {
      Button(L10n.text("Open property")) { objectID = property.id }
      Button(L10n.text("Edit property")) { open(property, .property) }.disabled(hidden)
      Button(L10n.text("Record valuation")) { add(.valuation, to: property, related: nil) }.disabled(hidden)
    } label: {
      Image(systemName: "ellipsis.circle")
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L10n.text("Actions"))
  }

  private func editRecord(_ row: EstateRecord) {
    let property = row.owner.withNativePlanningInputs
    var entry = property.entries.first { $0.id == row.id } ?? row.entry
    if entry.kind == .acquisition { entry.values["completion"] = property.plannedConstructionEnd }
    open(property, .record(entry))
  }

  private func savePlanning(_ property: RealEstateProperty) {
    let stamp = DocumentStamp(access)
    Task {
      do { _ = try await persist(property.withNativePlanningInputs, stamp: stamp) }
      catch { access.error = error.localizedDescription }
    }
  }

  private func moveOut(_ row: EstateRecord) { open(row.owner, .moveOut(row.entry)) }

  private func chooseDebtSource(_ row: EstateRecord) {
    guard let choice = EstateWorkbookDebtChoice.archived(for: row.entry, in: row.owner) else { return }
    open(row.owner, .debtSource(row.entry, choice))
  }

  private func activateUnit(_ row: EstateRecord) {
    var unit = row.entry
    unit.planned = false
    open(row.owner, .record(unit))
  }

  private func confirmBalance(_ row: EstateRecord) {
    var property = row.owner
    if let index = property.entries.firstIndex(where: { $0.id == row.id }) {
      property.entries[index].planned = false
    }
    let balanceDay = max(day, row.entry.day)
    let balance = property.confirmed(.balance, through: balanceDay).last {
      $0.relatedID == row.id && $0.day == balanceDay
    } ?? RealEstateEntry(kind: .balance, name: RealEstateKind.balance.title, day: balanceDay, relatedID: row.id)
    open(property, .record(balance, confirmingLoan: row.entry.planned))
  }

  private func confirmDrawdown(_ row: EstateRecord) {
    let property = row.owner.withNativePlanningInputs
    guard var draft = property.entries.first(where: { $0.id == row.id && $0.kind == .draw && $0.planned })
    else { return }
    draft.planned = false
    open(property, .record(draft))
  }

  private func createLease(_ forecast: EstateRecord) {
    let start = max(day, forecast.entry.day)
    let available = forecast.owner.entries.filter { $0.kind == .unit && !$0.planned && $0.day <= start }
    let lease = RealEstateEntry(kind: .lease, name: RealEstateKind.lease.title, day: start,
      values: forecast.entry.values.filter { ["amount", "parking", "utilities"].contains($0.key) },
      relatedID: available.count == 1 ? available.first?.id : nil)
    open(forecast.owner, .record(lease))
  }

  private func openFile(_ path: String) {
    guard !hidden else { return }
    if !NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
      access.error = L10n.text("The linked file could not be opened.")
    }
  }

  private func requestRemoval(_ row: EstateRecord) {
    guard !hidden else { return }
    deletion = PendingDeletion(propertyID: row.owner.id, entry: row.entry, stamp: DocumentStamp(access))
  }

  private func open(_ property: RealEstateProperty, _ target: Editor.Target) {
    guard !hidden else { return }
    editor = Editor(property: property, stamp: DocumentStamp(access), target: target)
  }

  private func add(_ kind: RealEstateKind, to property: RealEstateProperty, related: UUID?) {
    let planned = property.status == .planning || kind.alwaysPlanned || kind == .milestone
    open(property, .record(RealEstateEntry(kind: kind, name: kind.title, day: day, planned: planned,
      relatedID: related)))
  }

  private func persist(_ property: RealEstateProperty, stamp: DocumentStamp) async throws -> Bool {
    guard !hidden else { return false }
    return try await RealEstateStore(document: access).save(property, expected: stamp)
  }

  private func remove(_ pending: PendingDeletion) {
    guard !hidden, pending.stamp == DocumentStamp(access),
      var property = properties.first(where: { $0.id == pending.propertyID })
    else { return }
    let entry = pending.entry
    let stamp = pending.stamp
    if entry.kind == .sale && property.status == .sold {
      access.error = L10n.text("Change the holding status before removing its sale.")
      return
    }
    property.entries.removeAll { $0.id == entry.id }
    Task {
      do { _ = try await persist(property, stamp: stamp) }
      catch { access.error = error.localizedDescription }
    }
  }

  private func chooseWorkbook(for property: UUID?) {
    guard !hidden, !reading, access.databaseReady else { return }
    let stamp = DocumentStamp(access)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .spreadsheet]
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    panel.message = L10n.text("Choose a LUMA9 Excel workbook")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard stamp == DocumentStamp(access), access.databaseReady else {
      access.error = L10n.text("The portfolio changed while the file picker was open. Choose the file again.")
      return
    }
    readWorkbook(url, target: property)
  }

  private func readWorkbook(_ url: URL, target: UUID?) {
    guard !hidden && !reading else { return }
    let stamp = DocumentStamp(access)
    reading = true
    importTask = Task {
      defer { reading = false }
      let worker = Task.detached(priority: .userInitiated) { try RealEstateWorkbook.load(url) }
      do {
        let draft = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, !hidden, stamp == DocumentStamp(access),
          target.map({ id in properties.contains { $0.id == id } }) ?? true else { return }
        editor = Editor(property: draft, stamp: stamp, target: .workbook(target))
      } catch {
        if !Task.isCancelled && stamp == DocumentStamp(access) { access.error = error.localizedDescription }
      }
    }
  }
}

