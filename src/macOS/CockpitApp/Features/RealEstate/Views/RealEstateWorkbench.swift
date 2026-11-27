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
  let consumeInitialEditor: () -> Void
  let selectSection: (RealEstateSection) -> Void
  @State private var workspaceSelection: EstateWorkspaceSelection
  @State private var cashBucket: String?
  @State private var cashSelection: EstateCashSelection?
  @State private var cashSave: EstateCashSave?
  @State private var showsMaintenance: Bool
  @State private var showsLeases = false

  private var objectID: UUID? {
    get { workspaceSelection.propertyID }
    nonmutating set { workspaceSelection.propertyID = newValue }
  }
  @State private var filter = "all"
  @State private var search = ""
  @State private var category: String?
  @StateObject private var inventoryReport = EstateReportLoader<EstateReportKey, EstateInventoryReport>()
  @StateObject private var holdingsHistoryReport = EstateReportLoader<EstateReportKey, RealEstateHoldingsHistory>()
  @StateObject private var propertyReport = EstateReportLoader<EstateReportKey, EstatePropertyReport>()
  @State private var choosingEntry = false
  @State private var selectedLoanID: UUID?
  @State private var entryKind: RealEstateKind?
  @State private var installmentOwner: RealEstateProperty?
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
      case property, record(RealEstateEntry, confirmingLoan: Bool = false, choosesProperty: Bool = false,
        choosesLoanKind: Bool = false, startsJournalBooking: Bool = false)
      case moveOut(RealEstateEntry), workbook(UUID?)
      case activation, workbookActual, installmentPayment(RealEstateEntry)
    }
  }

  package init(access: any DocumentEditing, document: PortfolioDocument, section: RealEstateSection,
    date: Date,
    selectSection: @escaping (RealEstateSection) -> Void,
    initialObjectID: UUID? = nil, initialEditorKind: RealEstateKind? = nil,
    initialWorkbook: RealEstateProperty? = nil, initialMaintenance: Bool = false,
    consumeInitialEditor: @escaping () -> Void = {}
  ) {
    self.access = access
    self.document = document
    self.section = section
    self.date = date
    self.selectSection = selectSection
    self.initialEditorKind = initialEditorKind
    self.initialWorkbook = initialWorkbook
    self.consumeInitialEditor = consumeInitialEditor
    _workspaceSelection = State(initialValue: EstateWorkspaceSelection(propertyID: initialObjectID))
    _showsMaintenance = State(initialValue: initialMaintenance)
  }

  private var properties: [RealEstateProperty] { document.realEstate ?? [] }
  private var selected: RealEstateProperty? { properties.first { $0.id == objectID } }
  private var recordOwner: RealEstateProperty? { selected ?? (properties.count == 1 ? properties.first : nil) }
  private var day: String { WorkbenchFormat.iso(date) }
  private var stamp: DocumentStamp { DocumentStamp(access) }

  package var body: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      header
      if section == .inventory {
        if let selected {
          EstatePropertyDetail(property: selected, document: document,
            key: EstateReportKey(document: stamp, day: day, propertyID: selected.id), snapshot: propertyReport,
            history: holdingsHistoryReport, back: { objectID = nil },
            editRecord: { editRecord(EstateRecord(owner: selected, entry: $0)) },
            addAcquisition: { add(.acquisition, to: selected, related: nil) }, selectSection: navigate,
            openWorkbookActual: { open(selected, .workbookActual) })
        } else {
          EstateInventory(document: document, stamp: stamp, date: date, search: $search, filter: $filter,
            category: $category, snapshot: inventoryReport, open: { objectID = $0 },
            navigate: { section, id in objectID = id; navigate(section) }, actions: { AnyView(propertyActions($0)) })
        }
      } else {
        EstateRecordsPage(section: section, properties: properties, document: document, stamp: stamp, date: date,
          objectID: $workspaceSelection.propertyID, open: editRecord, add: add, moveOut: moveOut, remove: requestRemoval,
          switchPage: navigate, openRentReceipts: openRentReceipts,
          confirmLoan: confirmLoan, confirmBalance: confirmBalance, confirmDrawdown: confirmDrawdown,
          recordInstallmentPayment: recordInstallmentPayment, journalDates: workspaceSelection.journalDates,
          journalFilter: workspaceSelection.journalFilter, journalSearch: workspaceSelection.journalSearch,
          showsMaintenance: $showsMaintenance, showsLeases: $showsLeases, cashBucket: $cashBucket,
          cashSelection: $cashSelection, cashSave: $cashSave,
          selectedLoanID: $selectedLoanID).id(section)
      }
    }
    .onChange(of: document.realEstate?.map(\.id)) { _, ids in
      if let objectID, !(ids ?? []).contains(objectID) { self.objectID = nil }
    }
    .onChange(of: hidden) { _, isHidden in
      if isHidden { search = ""; choosingEntry = false; workspaceSelection.journalSearch = "" }
    }
    .onChange(of: section) { _, section in
      choosingEntry = false
      if section != .journal { resetJournal() }
    }
    .onChange(of: choosingEntry) { _, choosing in
      if !choosing { installmentOwner = nil }
    }
    .onAppear {
      if let initialEditorKind, let selected {
        if initialEditorKind == .acquisition, selected.status == .planning {
          open(selected, .activation)
        } else if initialEditorKind == .expense, selected.sourceSheets?.contains(where: { $0.id.hasSuffix("-Ist") }) == true {
          open(selected, .workbookActual)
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
        let isNew = !properties.contains { $0.id == edit.property.id }
        PropertyEditor(property: edit.property, new: isNew,
          hasHistory: !edit.property.entries.isEmpty, originalStatus: edit.property.status) { property in
          if try await persist(property, stamp: edit.stamp) {
            objectID = property.id
            if isNew {
              selectSection(.inventory)
            }
            return true
          }
          return false
        }
      case .record(let row, let confirmingLoan, let choosesProperty, let choosesLoanKind, let startsJournalBooking):
        let new = !edit.property.entries.contains { $0.id == row.id }
        let removal: (() async throws -> Bool)? = new ? nil : {
          try await remove(PendingDeletion(propertyID: edit.property.id, entry: row, stamp: edit.stamp))
        }
        if row.kind == .valuation {
          EstateValuationEditor(property: edit.property, entry: row, document: document, isNew: new, remove: removal) {
            try await saveRecord($0, in: edit)
          }.id(edit.id)
        } else if row.kind == .unit || row.kind == .maintenance {
          EstateUnitEditor(property: edit.property, entry: row, document: document, reportingDay: day,
            isNew: new, choices: choosesProperty ? properties : [], remove: removal
          ) { draft, owner in
            try await saveRecord(draft, in: edit, owner: owner)
          }.id(edit.id)
        } else {
          let cashContext = section == .cashFlow && RealEstateKind.cashPaymentKinds.contains(row.kind)
            ? cashPaymentContext : nil
          let journal = section == .journal && RealEstateSection.journal.kinds.contains(row.kind)
          let choices = entryChoices(row, owner: edit.property, choosesProperty: choosesProperty,
            choosesLoanKind: choosesLoanKind, cashContext: new ? cashContext : nil, journal: journal && new)
          EstateEntryEditor(entry: row, property: edit.property, document: document, reportStamp: edit.stamp, isNew: new,
            confirmingLoan: confirmingLoan, choices: choices, cashContext: cashContext,
            journalMode: journal ? (startsJournalBooking ? .choose : .ready) : nil, saveBatch: { rows in
              var property = edit.property
              for row in rows {
                if let index = property.entries.firstIndex(where: { $0.id == row.id }) {
                  property.entries[index] = row
                } else { property.entries.append(row) }
              }
              return try await persist(property, stamp: edit.stamp)
            }) { row, owner, another in
            let saved = try await saveRecord(row, in: edit, owner: owner)
            if saved {
              if section == .financing { selectedLoanID = row.kind == .loan ? row.id : row.relatedID }
              if section == .cashFlow && row.day <= day { cashSave = EstateCashSave(entry: row, propertyID: owner.id) }
              if another && access.documentIdentity == edit.stamp.identity,
                let current = access.document.realEstate?.first(where: { $0.id == owner.id }) {
                if cashContext != nil {
                  open(current, .record(cashDraft(row.kind, for: current, related: row.relatedID, day: row.day),
                    choosesProperty: objectID == nil))
                } else if journal {
                  open(current, .record(journalDraft(row.kind, for: current, related: row.relatedID, day: row.day),
                    choosesProperty: objectID == nil))
                } else { add(row.kind, to: current, related: row.relatedID) }
              }
            }
            return saved
          }.id(edit.id)
        }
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
            selectSection(.inventory)
            return true
          }
          return false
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
      case .installmentPayment(let milestone):
        EstateInstallmentPaymentSheet(property: edit.property, milestone: milestone, document: document,
          date: date, latestDate: .now) { property in
            try await persist(property, stamp: edit.stamp)
          }.id(edit.id)
      }
    }
    .confirmationDialog(L10n.text("Remove this property record?"), isPresented: Binding(
      get: { deletion != nil }, set: { if !$0 { deletion = nil } }
    ), titleVisibility: .visible, presenting: deletion) { pending in
      Button(L10n.text("Remove"), role: .destructive) {
        Task {
          do { _ = try await remove(pending) }
          catch { access.error = error.localizedDescription }
        }
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(L10n.text("Any linked bank transaction remains in the account journal."))
    }
    .onDisappear { importTask?.cancel() }
  }

  private func navigate(_ destination: RealEstateSection) {
    resetJournal()
    selectSection(destination)
  }

  private func resetJournal() {
    workspaceSelection.journalDates = nil
    workspaceSelection.journalFilter = .all
    workspaceSelection.journalSearch = ""
  }

  private func openRentReceipts(_ property: RealEstateProperty, _ receipts: [RealEstateEntry]) {
    let dates = receipts.compactMap { WorkbenchFormat.day($0.day) }
    guard let first = dates.min(), let last = dates.max() else { return }
    objectID = property.id
    workspaceSelection.journalDates = first...last
    workspaceSelection.journalFilter = .receipts(Set(receipts.map(\.id)))
    workspaceSelection.journalSearch = ""
    selectSection(.journal)
  }

  private var pageSubtitle: String {
    if section == .values { return "" }
    if section == .inventory {
      if let selected {
        let status = selected.isBeforeHandover(at: day) ? L10n.text("Under construction") : selected.status.title
        return [selected.address, selected.category, status].filter { !$0.isEmpty }.joined(separator: " · ")
      }
      let held = properties.filter { $0.belongsToHoldings(at: day) }.count
      let building = properties.filter { $0.isBeforeHandover(at: day) }.count
      return (held == 1 ? L10n.text("1 property held") : L10n.text("%lld properties held", held))
        + " · " + L10n.text("%lld in construction", building)
    }
    if section == .construction {
      let scoped = properties.filter { objectID == nil || $0.id == objectID }
      let projects = EstateWorkspaceSelection.constructionProjects(scoped)
      if projects.count == 1, let project = projects.first {
        let handover = project.plannedConstructionEnd.map {
          L10n.text("Planned completion") + " " + WorkbenchFormat.dayLabel($0)
        }
        return [project.name, handover].compactMap { $0 }.joined(separator: " · ")
      }
    }
    let subtitle = section == .units
      ? (showsMaintenance ? "Maintenance tasks, due dates and budgets" : "Use and details by property") : section.subtitle
    return [selected?.name, L10n.text(subtitle)].compactMap { $0 }.joined(separator: " · ")
  }

  private var header: some View {
    let title = section == .units && showsMaintenance ? L10n.text("Maintenance") : section.title
    return PageTitle(title: selected.flatMap { section == .inventory ? $0.name : nil } ?? title,
      subtitle: pageSubtitle) {
      HStack {
        if section == .inventory && selected == nil {
          Menu {
            Button(L10n.text("Existing property")) { createProperty(status: .owned, debtFree: false) }
            Button(L10n.text("New construction")) { createProperty(status: .planning, debtFree: false) }
            Button(L10n.text("Debt-free property")) { createProperty(status: .owned, debtFree: true) }
          } label: {
            Label(L10n.text("Add property"), systemImage: "plus")
          }.fixedSize().disabled(hidden)
        } else {
          if section == .inventory, let selected {
            if reading { ProgressView().controlSize(.small) }
            if selected.sourceName != nil {
              Button(L10n.text("Update from Excel…")) { chooseWorkbook(for: selected.id) }
                .disabled(hidden || reading)
            }
            Button(L10n.text("Edit property")) { open(selected, .property) }.disabled(hidden)
            if selected.status == .planning {
              Button(L10n.text("Add to property holdings")) { open(selected, .activation) }
                .cockpitProminentButtonStyle().disabled(hidden)
            }
          }
          if [.units, .journal, .financing, .construction, .values, .cashFlow].contains(section)
            || (section == .rental && !showsLeases) {
            recordButton
          } else if !section.kinds.isEmpty {
            addMenu.cockpitProminentButtonStyle().fixedSize()
          }
        }
      }
    }
  }

  private func createProperty(status: RealEstateStatus, debtFree: Bool) {
    open(RealEstateProperty(name: "", currency: document.baseCurrency, status: status, debtFree: debtFree), .property)
  }

  private var recordButton: some View {
    let kinds = recordKinds
    let singleKind = kinds.count == 1 ? kinds.first : nil
    let button = Button {
      if section == .journal, let owner = recordOwner ?? properties.first {
        open(owner, .record(journalDraft(.rent, for: owner, related: nil, day: day),
          choosesProperty: recordOwner == nil, startsJournalBooking: true))
      } else if section == .cashFlow,
        let owner = recordOwner ?? properties.first(where: { $0.id == cashSelection?.bookingPropertyID })
          ?? properties.first {
        open(owner, .record(cashDraft(.rent, for: owner, related: nil, day: cashSelection?.period?.end ?? day),
          choosesProperty: objectID == nil))
      } else if section == .financing,
        let owner = recordOwner ?? properties.first(where: { property in
          property.entries.contains { $0.id == selectedLoanID && $0.kind == .loan }
        }) ?? properties.first {
        open(owner, .record(newRecord(.loan, for: owner, related: nil),
          choosesProperty: recordOwner == nil, choosesLoanKind: true))
      } else if let kind = singleKind, let owner = recordOwner {
        add(kind, to: owner, related: nil)
      } else if section == .units, let kind = singleKind, let owner = properties.first {
        open(owner, .record(newRecord(kind, for: owner, related: nil), choosesProperty: true))
      } else {
        entryKind = singleKind
        choosingEntry = true
      }
    } label: {
      Label(section == .journal ? L10n.text("Record Transaction")
        : section == .cashFlow ? L10n.text("Record payment") : singleKind?.addTitle ?? L10n.text("Add record"),
        systemImage: "plus")
    }
    return Group {
      if section == .journal { button.buttonStyle(WorkbenchSolidActionStyle()) }
      else { button.cockpitProminentButtonStyle() }
    }
    .fixedSize(horizontal: true, vertical: false)
    .disabled(hidden || properties.isEmpty)
    .popover(isPresented: $choosingEntry, arrowEdge: .bottom) { recordPicker }
  }

  private var recordKinds: [RealEstateKind] {
    if section == .units { return [showsMaintenance ? .maintenance : .unit] }
    if section == .rental && !showsLeases { return [.rent] }
    return section.kinds
  }

  private var recordPicker: some View {
    let milestones = installmentOwner.map { openInstallments(for: $0) } ?? []
    let rowCount = installmentOwner != nil ? milestones.count + 1
      : entryKind == nil ? recordKinds.count : properties.count
    let title = installmentOwner != nil ? L10n.text("Construction milestone")
      : entryKind?.addTitle ?? L10n.text("Add record")
    return SelectionPopover(title: title, width: 320,
      listHeight: min(CGFloat(rowCount * 44), 280)) {
      EmptyView()
    } filters: {
      EmptyView()
    } rows: {
      if let owner = installmentOwner {
        ForEach(milestones) { milestone in
          SelectionOptionRow(title: milestone.name, detail: WorkbenchFormat.dayLabel(milestone.day),
            symbol: "flag", selected: false, action: {
            choosingEntry = false
            recordInstallmentPayment(EstateRecord(owner: owner, entry: milestone))
          }) { EmptyView() }
        }
        SelectionOptionRow(title: L10n.text("Record purchase payment manually"), symbol: "receipt", selected: false, action: {
          choosingEntry = false
          add(.purchasePayment, to: owner, related: nil)
        }) { EmptyView() }
      } else if let kind = entryKind {
        ForEach(properties) { owner in
          SelectionOptionRow(title: owner.name, symbol: "house", selected: false, action: {
            record(kind, for: owner)
          }) { EmptyView() }
        }
      } else {
        ForEach(recordKinds, id: \.self) { kind in
          SelectionOptionRow(title: kind.addTitle, symbol: section.icon, selected: false, action: {
            if let owner = recordOwner { record(kind, for: owner) }
            else { entryKind = kind }
          }) { EmptyView() }
        }
      }
    } footer: {
      if installmentOwner != nil {
        Button(L10n.text("Back"), systemImage: "chevron.left") { installmentOwner = nil }.estateActionStyle()
      } else if entryKind != nil, recordKinds.count > 1 {
        Button(L10n.text("Back"), systemImage: "chevron.left") { entryKind = nil }.estateActionStyle()
      }
    }
  }

  private func record(_ kind: RealEstateKind, for owner: RealEstateProperty) {
    if section == .construction, kind == .purchasePayment,
      owner.entries.contains(where: { $0.kind == .milestone }) {
      installmentOwner = owner
      return
    }
    choosingEntry = false
    add(kind, to: owner, related: nil)
  }

  private func openInstallments(for property: RealEstateProperty) -> [RealEstateEntry] {
    let paymentDay = min(day, WorkbenchFormat.iso(.now))
    return property.entries.filter { milestone in
      guard milestone.kind == .milestone else { return false }
      let payment = RealEstateInstallmentPayment(property: property, milestone: milestone, document: document,
        day: paymentDay)
      return (payment.installment.outstandingPayment ?? 0) > 0
    }.sorted { ($0.day, $0.name) < ($1.day, $1.name) }
  }

  private var addMenu: some View {
    Menu {
      ForEach(section.kinds, id: \.self) { kind in
        if let owner = recordOwner {
          Button(kind.addTitle) { add(kind, to: owner, related: nil) }
        } else {
          Menu(kind.addTitle) {
            ForEach(properties) { owner in Button(owner.name) { add(kind, to: owner, related: nil) } }
          }
        }
      }
    } label: {
      Label(L10n.text("Add record"), systemImage: "plus")
    }
    .disabled(hidden || properties.isEmpty)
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
    let property = row.owner.withWorkbookTerms
    var entry = property.entries.first { $0.id == row.id } ?? row.entry
    if entry.kind == .acquisition { entry.values["completion"] = property.plannedConstructionEnd }
    open(property, .record(entry))
  }

  private func moveOut(_ row: EstateRecord) { open(row.owner, .moveOut(row.entry)) }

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

  private func confirmLoan(_ row: EstateRecord) {
    let property = row.owner.withWorkbookTerms
    guard var loan = property.entries.first(where: { $0.id == row.id && $0.kind == .loan }) else { return }
    loan.planned = false
    open(property, .record(loan))
  }

  private func confirmDrawdown(_ row: EstateRecord) {
    let property = row.owner.withWorkbookTerms
    guard var draft = property.entries.first(where: { $0.id == row.id && $0.kind == .draw && $0.planned })
    else { return }
    draft.planned = false
    open(property, .record(draft))
  }

  private func recordInstallmentPayment(_ row: EstateRecord) {
    guard let property = access.document.realEstate?.first(where: { $0.id == row.owner.id }),
      let milestone = property.entries.first(where: { $0.id == row.id && $0.kind == .milestone }) else { return }
    open(property, .installmentPayment(milestone))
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
    open(property, .record(newRecord(kind, for: property, related: related),
      choosesLoanKind: section == .financing && RealEstateSection.financing.kinds.contains(kind)))
  }

  private var cashPaymentContext: EstateCashPaymentContext {
    let window = cashSelection?.window ?? EstateCashWindow(start: monthStart, end: day, yearly: false)
    return .init(window: window, reportingDay: day, propertyID: objectID)
  }

  private var monthStart: String { String(day.prefix(7)) + "-01" }

  private func entryChoices(_ row: RealEstateEntry, owner: RealEstateProperty, choosesProperty: Bool,
    choosesLoanKind: Bool, cashContext: EstateCashPaymentContext?, journal: Bool
  ) -> EstateEntryChoices? {
    let choices = choosesProperty ? properties : [owner]
    if journal {
      return .init(properties: choices, preferredLoanID: nil, kinds: RealEstateSection.journal.kinds,
        draft: { kind, property, related, day in journalDraft(kind, for: property, related: related, day: day) })
    }
    if cashContext != nil {
      return .init(properties: choices, preferredLoanID: nil, kinds: RealEstateKind.cashPaymentKinds,
        draft: { kind, property, related, day in cashDraft(kind, for: property, related: related, day: day) })
    }
    if choosesLoanKind {
      return .init(properties: choices, preferredLoanID: row.relatedID ?? selectedLoanID,
        kinds: RealEstateSection.financing.kinds, draft: { kind, property, related, day in
          var draft = newRecord(kind, for: property, related: related)
          draft.day = day
          return draft
        })
    }
    return nil
  }

  private func journalDraft(_ kind: RealEstateKind, for property: RealEstateProperty, related: UUID?,
    day: String
  ) -> RealEstateEntry {
    if kind.alwaysPlanned {
      var draft = newRecord(kind, for: property, related: nil)
      draft.day = day
      return draft
    }
    var draft = cashDraft(kind, for: property, related: related, day: day)
    if kind == .taxPayment { draft.values["taxYear"] = String(day.prefix(4)) }
    return draft
  }

  private func cashDraft(_ kind: RealEstateKind, for property: RealEstateProperty, related: UUID?,
    day: String
  ) -> RealEstateEntry {
    var draft = newRecord(kind, for: property, related: related)
    draft.day = day
    draft.planned = false
    if kind == .reserve || kind == .settlement { draft.values["direction"] = "receipt" }
    if kind == .constructionInterest { draft.values["category"] = "construction" }
    if kind == .rent { draft.values["period"] = String(day.prefix(7)) }
    let matches = property.entries.filter {
      draft.acceptsRelation($0) && $0.effectiveStatus(at: day) == .active
    }
    if let related, matches.contains(where: { $0.id == related }) { draft.relatedID = related }
    else { draft.relatedID = matches.count == 1 ? matches.first?.id : nil }
    return draft
  }

  private func newRecord(_ kind: RealEstateKind, for property: RealEstateProperty, related: UUID?) -> RealEstateEntry {
    let isLoanRecord = kind == .balance || (kind == .loan && section == .financing)
    let planned = kind.alwaysPlanned || kind == .milestone || (property.status == .planning && !kind.isCashFlow && !isLoanRecord)
    var values: [String: String] = [:]
    if kind == .taxPayment { values = ["taxYear": String(day.prefix(4)), "direction": "payment"] }
    var draft = RealEstateEntry(kind: kind, name: kind.title, day: day, planned: planned, values: values, relatedID: related)
    if kind == .acquisition { draft.values["completion"] = property.plannedConstructionEnd }
    if kind == .loan && property.isBeforeHandover(at: day) { draft.tracksLoanFromStart = true }
    return draft
  }

  private func persist(_ property: RealEstateProperty, stamp: DocumentStamp) async throws -> Bool {
    guard !hidden else { return false }
    return try await RealEstateStore(document: access).save(property, expected: stamp)
  }

  private func saveRecord(_ row: RealEstateEntry, in edit: Editor, owner: RealEstateProperty? = nil) async throws -> Bool {
    var property = owner ?? edit.property
    property.applyRecord(row)
    if row.kind == .sale && !row.planned { property.status = .sold }
    return try await persist(property, stamp: edit.stamp)
  }

  private func remove(_ pending: PendingDeletion) async throws -> Bool {
    guard !hidden, pending.stamp == DocumentStamp(access),
      var property = properties.first(where: { $0.id == pending.propertyID })
    else { return false }
    let entry = pending.entry
    if entry.kind == .sale && property.status == .sold {
      throw EstateInputError(L10n.text("Change the holding status before removing its sale."))
    }
    property.entries.removeAll { $0.id == entry.id }
    return try await persist(property, stamp: pending.stamp)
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

