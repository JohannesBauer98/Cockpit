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
  private var month: String { String(day.prefix(7)) }
  private var monthStart: String { month + "-01" }

  package var body: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if !showsNativePlanning { header }
      if section == .inventory {
        if let selected { propertyDetail(selected) }
        else { inventory }
      } else {
        EstateRecordsPage(section: section, properties: properties, document: document, date: date,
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
        EstateEntryEditor(entry: row, property: edit.property, document: document, isNew: new,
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
        ? [statusLabel($0), $0.category, WorkbenchFormat.dayLabel(day)].filter { !$0.isEmpty }.joined(separator: " · ")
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

  private var inventory: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      EstateHoldingMetrics(document: document, day: day)
      inventoryFilters
      let visible = properties.filter(matches)
      if properties.isEmpty {
        Panel {
          ContentUnavailableView(L10n.text("Add your first property"), systemImage: "house")
        }
      } else {
        EstateTable(title: L10n.text("My properties"),
          headers: ["Property", "Status", "Property value", "Outstanding debt", "Equity", "Cash flow"].map { L10n.text($0) },
          rows: visible.map(inventoryRow), financialColumns: [2, 3, 4, 5],
          open: { objectID = $0 }, actions: { id in
            guard let owner = visible.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
            return AnyView(propertyActions(owner))
          })
        inventoryCharts
      }
    }
  }

  private var inventoryFilters: some View {
    let hasFilters = !search.isEmpty || category != nil || filter != "all"
    let onReset: (() -> Void)? = hasFilters ? { resetInventory() } : nil
    return EstateFilterPanel(searchLabel: L10n.text("Search properties"), search: $search, reset: onReset) {
      inventoryStatusFilter
      inventoryCategoryFilter
    }
  }

  private var inventoryStatusFilter: some View {
    let statuses = [RealEstateStatus.planning, .archived, .sold]
    return EstateChoice<String>(title: L10n.text("Status"), symbol: "line.3.horizontal.decrease",
      selection: $filter, values: ["all", "financed", "free"] + statuses.map(\.rawValue)) { value in
        switch value {
        case "financed": L10n.text("Financed")
        case "free": L10n.text("Debt-free")
        default: RealEstateStatus(rawValue: value)?.title ?? L10n.text("Active properties")
        }
      }
  }

  private var inventoryCategoryFilter: some View {
    let categories = Set(properties.map(\.category).filter { !$0.isEmpty }).sorted()
    let values: [String?] = [nil] + categories.map { Optional($0) }
    return EstateChoice<String?>(title: L10n.text("Type"), symbol: "building.2", selection: $category,
      values: values) { $0 ?? L10n.text("All property types") }
  }

  private func resetInventory() {
    search = ""
    category = nil
    filter = "all"
  }

  private var inventoryCharts: some View {
    let through = chartPeriod == .custom ? chartDates.map { WorkbenchFormat.iso($0.upperBound) } ?? day : day
    let start = chartPeriod == .custom ? chartDates?.lowerBound : chartPeriod.startDate(ending: date)
    let held = properties.filter { $0.belongsToHoldings(at: day) }
    let fx = try? PortfolioFX(document)
    let valuationDay = day
    let currency = document.baseCurrency
    let breakdown = held.compactMap { owner -> EstateBreakdownChart.Row? in
      guard let value = owner.value(at: day), let debt = owner.debt(at: day, in: document), value >= debt else { return nil }
      func converted(_ amount: Decimal) -> Decimal? {
        if owner.currency == currency { return amount }
        guard let raw = try? fx?.convert(NSDecimalNumber(decimal: amount).stringValue,
          from: owner.currency, to: currency, date: valuationDay)
        else { return nil }
        return WorkbenchFormat.decimal(raw)
      }
      guard let equity = converted(value - debt), let balance = converted(debt) else { return nil }
      return .init(id: owner.id.uuidString, name: owner.name, first: equity, second: balance)
    }
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Spacer()
        ChartPeriodControl(period: $chartPeriod, dates: chartDates ?? (date...date), applyDates: { chartDates = $0 }) {
          SelectionFieldLabel(title: $0.title, symbol: "calendar")
        }
      }
      WorkbenchColumns(minimumPrimaryWidth: 442, secondaryWidth: 325, equalHeights: true) {
        EstateTimeChart(title: L10n.text("Property holdings over time"),
          subtitle: L10n.text("Confirmed valuations and outstanding debt"), currency: document.baseCurrency,
          points: holdingsHistory(document, through: through, from: start.map { WorkbenchFormat.iso($0) }),
          style: .step)
        EstateBreakdownChart(title: L10n.text("Financing by property"),
          subtitle: L10n.text("Properties with known values and nonnegative equity"),
          firstLabel: L10n.text("Equity"), secondLabel: L10n.text("Outstanding debt"),
          unit: document.baseCurrency, rows: breakdown)
      }
    }
  }

  private func inventoryRow(_ property: RealEstateProperty) -> EstateTableRow {
    let value = property.status == .planning ? nil : property.value(at: day)
    let debt = property.status == .planning ? nil : property.debt(at: day, in: document)
    let equity = value.flatMap { v in debt.map { v - $0 } }
    let cash = property.status == .planning ? nil : property.cashFlow(from: monthStart, through: day, in: document)
    return EstateTableRow(id: property.id, cells: [
      .init(text: property.name, label: property.category),
      .init(text: statusLabel(property), pill: property.status == .owned && debt != nil),
      .money(value, currency: property.currency), .money(debt, currency: property.currency),
      .money(equity, currency: property.currency), .money(cash, currency: property.currency)
    ], icon: "house")
  }

  private func matches(_ property: RealEstateProperty) -> Bool {
    let query = WorkbenchFormat.trimmed(search)
    guard (category == nil || category == property.category),
      query.isEmpty || property.name.localizedCaseInsensitiveContains(query)
        || property.address.localizedCaseInsensitiveContains(query) || property.category.localizedCaseInsensitiveContains(query)
    else { return false }
    switch filter {
    case "all": return [.owned, .planning].contains(property.status)
    case "free": return property.status == .owned && property.debt(at: day, in: document) == 0
    case "financed": return property.status == .owned && property.confirmed(.loan, through: day).count > 0
        && property.debt(at: day, in: document) != 0
    default: return property.status.rawValue == filter
    }
  }

  private func statusLabel(_ property: RealEstateProperty) -> String {
    guard property.status == .owned else { return property.status.title }
    if let debt = property.debt(at: day, in: document) {
      return L10n.text(debt == 0 ? "Debt-free" : "Financed")
    }
    return L10n.text("Balance unconfirmed")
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

  private func propertyDetail(_ property: RealEstateProperty) -> some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      Button(L10n.text("Back to holdings"), systemImage: "chevron.left") { objectID = nil }
        .buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal)
      if property.status == .planning {
        let plan = property.projection(in: document, at: day, horizon: 10)
        let loans = property.entries.filter { $0.kind == .loan && $0.planned }.compactMap { $0.number("amount") }
        let forecast = property.entries.first { $0.kind == .rentPlan }
        HStack {
          MetricCard(title: L10n.text("Total investment"), value: estateMoney(plan.investment, property.currency),
            detail: L10n.text("Purchase price and closing costs"), symbol: "house")
          MetricCard(title: L10n.text("Loan commitments"), value: estateMoney(loans.isEmpty ? nil : loans.reduce(0, +), property.currency),
            detail: L10n.text("Planned"), symbol: "building.columns")
          MetricCard(title: L10n.text("Monthly base and parking rent"),
            value: estateMoney(forecast?.number("amount").map { $0 + (forecast?.number("parking") ?? 0) }, property.currency),
            detail: L10n.text("Planned"), symbol: "key")
          MetricCard(title: L10n.text("Funding buffer"), value: estateMoney(plan.purchaseFundingBuffer, property.currency),
            detail: L10n.text("Before construction and operating costs"), symbol: "wallet.bifold")
        }
      } else {
        let value = property.value(at: day)
        let debt = property.debt(at: day, in: document)
        HStack {
          MetricCard(title: L10n.text("Property value"), value: estateMoney(value, property.currency),
            detail: WorkbenchFormat.dayLabel(property.confirmed(.valuation, through: day).last?.day),
            symbol: "house")
          MetricCard(title: L10n.text("Outstanding debt"), value: estateMoney(debt, property.currency),
            detail: L10n.text("Confirmed balances"), symbol: "building.columns")
          MetricCard(title: L10n.text("Equity"), value: estateMoney(value.flatMap { amount in debt.map { amount - $0 } }, property.currency),
            detail: statusLabel(property), symbol: "chart.line.uptrend.xyaxis")
          MetricCard(title: L10n.text("Cash flow"), value: estateMoney(
            property.cashFlow(from: monthStart, through: day, in: document), property.currency),
            detail: month, symbol: "wallet.bifold")
        }
      }
      WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 310, equalHeights: true) {
        if property.status == .planning && property.usesNativePlanning {
          let plan = property.projection(in: document, at: day, horizon: 10)
          EstateTimeChart(title: L10n.text("Forecast value and debt"), subtitle: L10n.text("Calculated year-end values"),
            currency: property.currency, points: estateNativeForecast(plan.years), yearDates: true,
            incomplete: plan.years.contains { $0.debt == nil || $0.value == nil })
        } else if property.status == .planning {
          let archive = estateForecast(property.entries, property: property)
          EstateTimeChart(title: L10n.text("Forecast value and debt"), subtitle: L10n.text("Editable annual forecasts"),
            currency: property.currency, points: archive.points, incomplete: archive.incomplete)
        } else {
          EstateTimeChart(title: L10n.text("Value history"), subtitle: WorkbenchFormat.dayLabel(day),
            currency: property.currency, points: propertyHistory(property), style: .step)
        }
        reportPanel(L10n.text("Property details"), subtitle: property.address) {
          LabeledContent(L10n.text("Status"), value: statusLabel(property))
          if let day = property.handoverDay {
            LabeledContent(L10n.text("Handover date"), value: WorkbenchFormat.dayLabel(day))
          }
          LabeledContent(L10n.text("Ownership (%)")) {
            FinancialValue(WorkbenchFormat.number(property.sharePercent) + " %")
          }
          if let yield = property.grossRentalYield(at: day) {
            LabeledContent(L10n.text("Gross rental yield")) {
              FinancialValue(WorkbenchFormat.percent(NSDecimalNumber(decimal: yield).doubleValue))
            }
          }
          if let acquisition = property.entries.first(where: { $0.kind == .acquisition }) {
            Button(L10n.text("Acquisition")) { editRecord(EstateRecord(owner: property, entry: acquisition)) }.disabled(hidden)
          }
          if let sale = property.entries.first(where: { $0.kind == .sale }) {
            Button(L10n.text("Sale")) { editRecord(EstateRecord(owner: property, entry: sale)) }.disabled(hidden)
          }
        }
      }
      reportPanel(L10n.text("Management")) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading) {
          ForEach(RealEstateSection.allCases.filter { $0 != .inventory }) { item in
            Button(item.title, systemImage: item.icon) { selectSection(item) }.help(item.title)
          }
        }
      }
      if let sheets = property.sourceSheets {
        DisclosureGroup(L10n.text("Workbook source")) {
          EstateWorkbookSource(sheets: sheets, source: property.sourceName ?? "")
        }
        if sheets.contains(where: { $0.id.hasSuffix("-Ist") }) {
          Button(L10n.text("Record a payment from Excel"), systemImage: "tablecells") {
            open(property, .workbookActual)
          }.disabled(hidden)
        }
      }
    }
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

  private func propertyHistory(_ property: RealEstateProperty) -> [EstatePoint] {
    var input = document
    input.realEstate = [property]
    input.baseCurrency = property.currency
    return holdingsHistory(input, through: day)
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

