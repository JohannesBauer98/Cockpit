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
  let selectSection: (RealEstateSection) -> Void
  @State private var objectID: UUID?
  @State private var filter = "all"
  @State private var search = ""
  @State private var editor: Editor?
  @State private var deletion: RealEstateEntry?
  @State private var filePicker = false
  @State private var reading = false
  @State private var importTask: Task<Void, Never>?
  @State private var historyFrom: Date?
  @Environment(\.hidesFinancialValues) private var hidden

  private struct Editor: Identifiable {
    let id = UUID()
    let property: RealEstateProperty
    let stamp: DocumentStamp
    let target: Target
    enum Target { case property, record(RealEstateEntry), workbook }
  }

  package init(access: any DocumentEditing, document: PortfolioDocument, section: RealEstateSection,
    date: Date, selectSection: @escaping (RealEstateSection) -> Void
  ) {
    self.access = access
    self.document = document
    self.section = section
    self.date = date
    self.selectSection = selectSection
  }

  private var properties: [RealEstateProperty] { document.realEstate ?? [] }
  private var selected: RealEstateProperty? { properties.first { $0.id == objectID } }
  private var day: String { WorkbenchFormat.iso(date) }
  private var month: String { String(day.prefix(7)) }
  private var monthStart: String { month + "-01" }

  package var body: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      header
      if section != .inventory || selected != nil { propertyScope }
      switch section {
      case .inventory:
        if let selected { propertyDetail(selected) }
        else { inventory }
      case .cashFlow:
        DatePicker(L10n.text("Report start (optional)"), selection: Binding(
          get: { historyFrom ?? WorkbenchFormat.day(monthStart) ?? date },
          set: { historyFrom = $0 }
        ), in: ...date, displayedComponents: .date)
        EstateCashFlow(properties: scopedProperties, document: document, through: day,
          from: historyFrom.map { min(day, WorkbenchFormat.iso($0)) } ?? monthStart)
      default:
        if section == .rental {
          EstateRentalReport(properties: scopedProperties, document: document, day: day, month: month)
        }
        if section == .values, let selected { EstateValuationHistory(property: selected, through: day) }
        if section == .financing { financingSummary }
        if section == .planning, let selected, let sheets = selected.sourceSheets {
          EstateWorkbookSource(sheets: sheets, source: selected.sourceName ?? "")
        }
        records
      }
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
      case .record(let row):
        EstateEntryEditor(entry: row, property: edit.property, document: document) { row in
          var property = edit.property
          if let index = property.entries.firstIndex(where: { $0.id == row.id }) { property.entries[index] = row }
          else { property.entries.append(row) }
          if row.kind == .sale && !row.planned { property.status = .sold }
          return try await persist(property, stamp: edit.stamp)
        }
      case .workbook:
        EstateWorkbookReview(property: edit.property) { property in
          if try await persist(property, stamp: edit.stamp) {
            objectID = property.id
            selectSection(.planning)
            return true
          }
          return false
        }
      }
    }
    .fileImporter(isPresented: $filePicker,
      allowedContentTypes: [UTType(filenameExtension: "xlsx") ?? .spreadsheet]) { result in
      do { readWorkbook(try result.get()) }
      catch { access.error = error.localizedDescription }
    }
    .confirmationDialog(L10n.text("Remove this property record?"), isPresented: Binding(
      get: { deletion != nil }, set: { if !$0 { deletion = nil } }
    ), titleVisibility: .visible, presenting: deletion) { entry in
      Button(L10n.text("Remove"), role: .destructive) { remove(entry) }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(L10n.text("Any linked bank transaction remains in the account journal."))
    }
    .onDisappear { importTask?.cancel() }
  }

  private var header: some View {
    PageTitle(title: selected.flatMap { section == .inventory ? $0.name : nil } ?? section.title,
      subtitle: WorkbenchFormat.dayLabel(day)) {
      if section == .inventory && selected == nil {
        if reading { ProgressView().controlSize(.small) }
        Button(L10n.text("Import Excel…")) { filePicker = true }.disabled(hidden || reading)
        Button(L10n.text("Add property"), systemImage: "plus") {
          open(RealEstateProperty(name: "", currency: document.baseCurrency), .property)
        }.cockpitProminentButtonStyle().disabled(hidden)
      } else if let selected {
        if section == .inventory {
          Button(L10n.text("Edit property")) { open(selected, .property) }.disabled(hidden)
        }
        if !section.kinds.isEmpty {
          Menu(L10n.text("Add record"), systemImage: "plus") {
            ForEach(section.kinds, id: \.self) { kind in
              Button(kind.title) { add(kind, to: selected) }
            }
          }.disabled(hidden)
        }
      }
    }
  }

  private var propertyScope: some View {
    HStack {
      Picker(L10n.text("Property"), selection: $objectID) {
        Text(L10n.text("All properties")).tag(UUID?.none)
        ForEach(properties) { property in Text(property.name).tag(Optional(property.id)) }
      }.fixedSize()
      Spacer()
      if section == .inventory && selected != nil {
        Button(L10n.text("Back to holdings"), systemImage: "chevron.left") { objectID = nil }
      }
    }
  }

  private var scopedProperties: [RealEstateProperty] {
    selected.map { [$0] } ?? properties
  }

  private var inventory: some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      EstateHoldingMetrics(document: document, day: day)
      HStack {
        TextField(L10n.text("Search properties"), text: $search).frame(maxWidth: 240)
        Spacer()
        Picker(L10n.text("Status"), selection: $filter) {
          Text(L10n.text("Active properties")).tag("all")
          Text(L10n.text("Financed")).tag("financed")
          Text(L10n.text("Debt-free")).tag("free")
          ForEach([RealEstateStatus.planning, .archived, .sold], id: \.self) { status in
            Text(status.title).tag(status.rawValue)
          }
        }.fixedSize()
      }
      let visible = properties.filter(matches)
      if visible.isEmpty {
        Panel {
          ContentUnavailableView(
            properties.isEmpty ? L10n.text("Add your first property") : L10n.text("No matching properties"),
            systemImage: "house")
        }
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 0) {
            PanelTitle(L10n.text("My properties")).padding(WorkbenchStyle.panelInset)
            Grid(alignment: .leading, horizontalSpacing: 17, verticalSpacing: 0) {
              GridRow {
                Text(L10n.text("Property")).gridColumnAlignment(.leading)
                Text(L10n.text("Status"))
                Text(L10n.text("Value")).gridColumnAlignment(.trailing)
                Text(L10n.text("Outstanding debt")).gridColumnAlignment(.trailing)
                Text(L10n.text("Equity")).gridColumnAlignment(.trailing)
                Text(L10n.text("Cash flow")).gridColumnAlignment(.trailing)
              }.font(.caption).foregroundStyle(.secondary).padding(.bottom, 8)
              Divider()
              ForEach(Array(visible.enumerated()), id: \.element.id) { index, property in
                inventoryRow(property).padding(.vertical, 9)
                if index < visible.count - 1 { Divider() }
              }
            }.padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
          }
        }
      }
    }
  }

  private func inventoryRow(_ property: RealEstateProperty) -> some View {
    let value = property.status == .planning ? nil : property.value(at: day)
    let debt = property.status == .planning ? nil : property.debt(at: day, in: document)
    let equity = value.flatMap { v in debt.map { v - $0 } }
    return GridRow {
      Button { objectID = property.id } label: {
        HStack {
          SymbolTile(name: property.name)
          Text(property.name).lineLimit(1).fontWeight(.semibold)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.buttonStyle(.plain)
      Text(statusLabel(property)).foregroundStyle(.secondary)
      FinancialValue(estateMoney(value, property.currency))
      FinancialValue(estateMoney(debt, property.currency))
      FinancialValue(estateMoney(equity, property.currency))
      FinancialValue(estateMoney(property.status == .planning ? nil
        : property.cashFlow(from: monthStart, through: day, in: document), property.currency))
    }.monospacedDigit()
  }

  private func matches(_ property: RealEstateProperty) -> Bool {
    guard search.isEmpty || property.name.localizedCaseInsensitiveContains(search)
      || property.address.localizedCaseInsensitiveContains(search) else { return false }
    switch filter {
    case "all": return [.owned, .planning].contains(property.status)
    case "free": return property.status == .owned && property.debt(at: day, in: document) == 0
    case "financed": return property.status == .owned && property.entries.contains {
      $0.kind == .loan && !$0.planned
    } && property.debt(at: day, in: document) != 0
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

  private func propertyDetail(_ property: RealEstateProperty) -> some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      HStack {
        MetricCard(title: L10n.text("Property value"), value: estateMoney(property.value(at: day), property.currency),
          detail: statusLabel(property), symbol: "house")
        MetricCard(title: L10n.text("Outstanding debt"), value: estateMoney(property.debt(at: day, in: document), property.currency),
          detail: L10n.text("Confirmed balances"), symbol: "building.columns")
        MetricCard(title: L10n.text("Cash flow"),
          value: estateMoney(property.cashFlow(from: monthStart, through: day, in: document), property.currency),
          detail: WorkbenchFormat.dayLabel(day), symbol: "chart.line.uptrend.xyaxis")
      }
      EstateValuationHistory(property: property, through: day)
      Panel {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(L10n.text("Property details"), [property.category, property.address].filter { !$0.isEmpty }.joined(separator: " · "))
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading) {
            ForEach(RealEstateSection.allCases.filter { $0 != .inventory }) { item in
              Button(item.title, systemImage: item.icon) { selectSection(item) }
            }
          }
        }.padding(WorkbenchStyle.panelInset)
      }
      records
    }
  }

  private var financingSummary: some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(L10n.text("Confirmed balances"), WorkbenchFormat.dayLabel(day))
        ForEach(scopedProperties) { property in
          ForEach(property.confirmed(.loan, through: day)) { loan in
            LabeledContent(property.name + " · " + loan.name) {
              FinancialValue(estateMoney(property.balance(for: loan, at: day), property.currency))
            }
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private var records: some View {
    VStack(alignment: .leading, spacing: 14) {
      ForEach(scopedProperties) { property in
        let entries = property.entries.filter { section.kinds.contains($0.kind) }.sorted { $0.day > $1.day }
        if selected != nil || !entries.isEmpty { recordPanel(property, entries: entries) }
      }
      if selected == nil && !scopedProperties.contains(where: { property in
        property.entries.contains { section.kinds.contains($0.kind) }
      }) {
        Panel { ContentUnavailableView(L10n.text("Select a property to add records"), systemImage: section.icon) }
      }
    }
  }

  private func recordPanel(_ property: RealEstateProperty, entries: [RealEstateEntry]) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(title: selected == nil ? property.name : L10n.text("Records")) {
          if selected == nil {
            Button(L10n.text("Open property")) { objectID = property.id }
          }
        }.padding(WorkbenchStyle.panelInset)
        if entries.isEmpty {
          Text(L10n.text("No records yet")).foregroundStyle(.secondary).padding(WorkbenchStyle.panelInset)
        }
        ForEach(entries) { entry in
          Divider()
          recordRow(entry, property: property).padding(.horizontal, WorkbenchStyle.panelInset).padding(.vertical, 8)
        }
      }
    }
  }

  private func recordRow(_ entry: RealEstateEntry, property: RealEstateProperty) -> some View {
    HStack(spacing: 12) {
      Text(WorkbenchFormat.dayLabel(entry.day)).foregroundStyle(.secondary).monospacedDigit().frame(width: 100, alignment: .leading)
      VStack(alignment: .leading, spacing: 3) {
        Button(entry.name) { open(property, .record(entry)) }.buttonStyle(.plain).fontWeight(.semibold)
          .disabled(hidden)
        HStack {
          Text(entry.kind.title)
          if entry.planned { Text(L10n.text("Planned")).foregroundStyle(WorkbenchStyle.teal) }
          if !entry.hasCurrentLink(in: document, currency: property.currency) {
            Label(L10n.text("Review payment link"), systemImage: "exclamationmark.triangle")
          }
        }.font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if entry.kind == .annualPlan {
        VStack(alignment: .trailing, spacing: 3) {
          FinancialValue(estateMoney(entry.number("amount"), property.currency))
          HStack {
            Text(L10n.text("Expected rent"))
            FinancialValue(estateMoney(entry.number("rent"), property.currency))
            Text(L10n.text("Outstanding debt"))
            FinancialValue(estateMoney(entry.number("balance"), property.currency))
          }.font(.caption).foregroundStyle(.secondary)
        }
      } else if let amount = entry.cashAmount ?? entry.number("amount") {
        FinancialValue(estateMoney(amount, property.currency))
      }
      Menu {
        Button(L10n.text("Edit")) { open(property, .record(entry)) }
        if entry.kind == .document, let file = entry.values["file"] {
          Button(L10n.text("Open File")) { NSWorkspace.shared.open(URL(fileURLWithPath: file)) }
        }
        Button(L10n.text("Remove"), role: .destructive) { deletion = entry; objectID = property.id }
      } label: {
        Image(systemName: "ellipsis.circle").accessibilityLabel(L10n.text("Actions"))
      }.menuStyle(.borderlessButton).fixedSize().disabled(hidden)
    }
  }

  private func open(_ property: RealEstateProperty, _ target: Editor.Target) {
    guard !hidden else { return }
    editor = Editor(property: property, stamp: DocumentStamp(access), target: target)
  }

  private func add(_ kind: RealEstateKind, to property: RealEstateProperty) {
    let planned = property.status == .planning || [.rentPlan, .annualPlan, .recurring, .scenario].contains(kind)
    open(property, .record(RealEstateEntry(kind: kind, name: kind.title, day: day, planned: planned)))
  }

  private func persist(_ property: RealEstateProperty, stamp: DocumentStamp) async throws -> Bool {
    guard !hidden else { return false }
    return try await RealEstateStore(document: access).save(property, expected: stamp)
  }

  private func remove(_ entry: RealEstateEntry) {
    guard !hidden, var property = selected, property.entries.contains(where: { $0.id == entry.id }) else { return }
    let stamp = DocumentStamp(access)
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

  private func readWorkbook(_ url: URL) {
    guard !hidden && !reading else { return }
    let stamp = DocumentStamp(access)
    reading = true
    importTask = Task {
      defer { reading = false }
      let worker = Task.detached(priority: .userInitiated) { try RealEstateWorkbook.load(url) }
      do {
        let draft = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, !hidden, stamp == DocumentStamp(access) else { return }
        editor = Editor(property: draft, stamp: stamp, target: .workbook)
      } catch {
        if !Task.isCancelled && stamp == DocumentStamp(access) { access.error = error.localizedDescription }
      }
    }
  }
}

