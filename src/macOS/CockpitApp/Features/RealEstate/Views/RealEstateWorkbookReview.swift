import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateWorkbookReview: View {
  let property: RealEstateProperty
  let properties: [RealEstateProperty]
  let initialTarget: UUID?
  let save: (RealEstateProperty) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var error: String?
  @State private var saving = false
  @State private var includeMapped = true
  @State private var targetID: UUID?
  @State private var defaultDebtSource: EstateWorkbookDebtSource?
  @State private var debtOverrides: [String: EstateWorkbookDebtSource] = [:]
  @State private var confirmsDifferentProperty = false

  init(property: RealEstateProperty, properties: [RealEstateProperty], initialTarget: UUID?,
    save: @escaping (RealEstateProperty) async throws -> Bool
  ) {
    self.property = property
    self.properties = properties
    self.initialTarget = initialTarget
    self.save = save
    let matches = properties.filter { $0.matchesWorkbookProperty(property) }
    _targetID = State(initialValue: initialTarget ?? properties.first {
      $0.sourceSheets != nil && $0.sourceSheets == property.sourceSheets
    }?.id ?? (matches.count == 1 ? matches.first?.id : nil))
  }

  private var target: RealEstateProperty? { properties.first { $0.id == targetID } }
  private var conflicts: [EstateWorkbookDebtChoice] { EstateWorkbookDebtChoice.conflicts(in: property) }

  var body: some View {
    let incoming = resolvedDraft
    let update = target.map { EstateWorkbookUpdate(incoming: incoming, target: $0, includeMapped: includeMapped) }
    let result = update?.property ?? incoming
    BookingEditorLayout(title: L10n.text("Review workbook"), subtitle: nil,
      symbol: "tablecells", validation: validation(result), error: error,
      actionTitle: target == nil ? L10n.text("Import plan") : L10n.text("Update property plan"),
      cancel: { dismiss() }, submit: { Task { await submit(result) } },
      submitAndNew: nil, showsValidationSuccess: false, contentHeight: 550, width: 900
    ) {
      VStack(alignment: .leading, spacing: 14) {
        overview(incoming: incoming)
        if includeMapped { mappedAmounts(incoming) }
        if includeMapped && !conflicts.isEmpty {
          DisclosureGroup(L10n.text("Archived workbook figures")) { debtReview }
        }
        if let update { updateReview(update) }
        if let sheets = property.sourceSheets {
          workbookActuals(sheets)
          DisclosureGroup(L10n.text("Workbook source")) {
            EstateWorkbookSource(sheets: sheets, source: property.sourceName ?? "")
          }
        }
      }
      .disabled(saving)
    }
    .interactiveDismissDisabled(saving)
  }

  private func mappedAmounts(_ incoming: RealEstateProperty) -> some View {
    let purchase = incoming.entries.first { $0.kind == .acquisition }
    let loanAmounts = incoming.entries.filter { $0.kind == .loan }.compactMap { $0.number("amount") }
    let rent = incoming.entries.first { $0.kind == .rentPlan }
    return BookingCard(L10n.text("Recognized planning amounts")) {
      valueLine("Purchase price", purchase?.number("amount"), incoming.currency)
      valueLine("Closing costs", purchase?.number("fees"), incoming.currency)
      valueLine("Total investment",
        purchase?.number("amount").flatMap { amount in purchase?.number("fees").map { amount + $0 } }, incoming.currency)
      valueLine("Planned financing", loanAmounts.isEmpty ? nil : loanAmounts.reduce(0, +), incoming.currency)
      valueLine("Planned monthly rent", rent?.number("amount").map { $0 + (rent?.number("parking") ?? 0) },
        incoming.currency)
    }
  }

  private func overview(incoming: RealEstateProperty) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 325, secondaryWidth: 360) {
      BookingCard(L10n.text("Workbook source")) {
        LabeledContent(L10n.text("Property"), value: property.name)
        LabeledContent(L10n.text("File"), value: property.sourceName ?? "—")
        LabeledContent(L10n.text("Worksheets"), value: (property.sourceSheets?.count ?? 0).formatted())
      }
      BookingCard(L10n.text("Import")) {
        Picker(L10n.text("Import destination"), selection: $targetID) {
          if initialTarget == nil { Text(L10n.text("New property")).tag(UUID?.none) }
          ForEach(properties) { Text($0.name).tag(Optional($0.id)) }
        }
        .disabled(initialTarget != nil)
        .onChange(of: targetID) { _, _ in
          defaultDebtSource = nil
          debtOverrides = [:]
          error = nil
          confirmsDifferentProperty = false
        }
        if let target, !target.matchesWorkbookProperty(property) {
          Toggle(L10n.text("Confirm the destination despite a different workbook name or address."),
            isOn: $confirmsDifferentProperty)
        }
        Toggle(L10n.text("Add mapped records as planning data"), isOn: $includeMapped)
        LabeledContent(L10n.text("Mapped planning records"), value: incoming.entries.count.formatted())
        Text(L10n.text("Workbook formulas are stored as cached values. All sheets are retained as source data."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var debtReview: some View {
    BookingCard(L10n.text("Different loan balances in the workbook")) {
      Text(L10n.text("These choices affect the archived annual rows. The Cockpit model calculates the balance from the contract and its dated movements."))
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        Text(L10n.text("Apply to all years"))
        ForEach(EstateWorkbookDebtSource.workbookChoices, id: \.self) { source in
          Button(source.title) {
            defaultDebtSource = source
            debtOverrides = [:]
          }
        }
        Spacer()
        Text(L10n.text("%lld open", conflicts.filter { choice(for: $0) == .unresolved }.count))
          .foregroundStyle(.secondary)
      }
      DisclosureGroup(L10n.text("Review or override individual years")) {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(conflicts) { conflict in
            HStack(spacing: 12) {
              Text(conflict.year).monospacedDigit().frame(width: 48, alignment: .leading)
              VStack(alignment: .leading, spacing: 3) {
                valueLine("Finanzierungsplan", conflict.financing, property.currency)
                valueLine("Jahres-Cashflow", conflict.cashFlow, property.currency)
                if let lookup = conflict.lookupYear, lookup != conflict.year {
                  Text(L10n.text("Cash-flow formula refers to financing year %@.", lookup))
                    .font(.caption).foregroundStyle(.secondary)
                }
              }
              Picker(L10n.text("Balance source for %@", conflict.year), selection: Binding(
                get: { choice(for: conflict) }, set: { debtOverrides[conflict.year] = $0 }
              )) {
                ForEach(sources(for: conflict), id: \.self) { source in
                  Text(source.title).tag(source).disabled(!conflict.supports(source, manual: previousBalance(conflict)))
                }
              }.labelsHidden().frame(width: 174)
            }
            Divider()
          }
        }.padding(.top, 8)
      }
    }
  }

  private func updateReview(_ update: EstateWorkbookUpdate) -> some View {
    let changes = update.changes
    let revisions = changes.filter(\.isUpdate)
    return BookingCard(L10n.text("Changes to the existing plan")) {
      LabeledContent(L10n.text("Changed planning records"), value: revisions.count.formatted())
      if changes.contains(where: { $0.before == nil }) {
        LabeledContent(L10n.text("Added planning records"), value: changes.filter { $0.before == nil }.count.formatted())
      }
      if changes.contains(where: { $0.after == nil }) {
        LabeledContent(L10n.text("Removed planning records"), value: changes.filter { $0.after == nil }.count.formatted())
      }
      if !revisions.isEmpty {
        LabeledContent(L10n.text("Changed amounts or quantities"), value: revisions.filter(\.quantitiesChanged).count.formatted())
        LabeledContent(L10n.text("Changed dates"), value: revisions.filter(\.datesChanged).count.formatted())
        LabeledContent(L10n.text("Changed sources"), value: revisions.filter(\.sourcesChanged).count.formatted())
      }
      LabeledContent(L10n.text("Confirmed records kept"), value: update.protectedCount.formatted())
      if let target, target.constructionCompletionDay != update.property.constructionCompletionDay {
        LabeledContent(L10n.text("Planned completion")) {
          Text(WorkbenchFormat.dayLabel(target.constructionCompletionDay) + " → " +
            WorkbenchFormat.dayLabel(update.property.constructionCompletionDay))
        }
      }
      if update.archivedSourceChanged {
        Label(L10n.text("Workbook archive will be updated"), systemImage: "tablecells")
          .font(.caption).foregroundStyle(.secondary)
      }
      if update.metadataOnlyCount > 0 {
        Text(L10n.text("Import metadata will be added to %lld additional records.",
          update.metadataOnlyCount)).font(.caption).foregroundStyle(.secondary)
      }
      if !changes.isEmpty {
        DisclosureGroup(L10n.text("Review changed fields")) {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(changes) { change in
              changeDetails(change)
              Divider()
            }
          }.padding(.top, 8)
        }
      }
    }
  }

  @ViewBuilder private func changeDetails(_ change: EstateWorkbookUpdate.Change) -> some View {
    if let entry = change.after ?? change.before {
      Text(entry.name).font(.subheadline.weight(.semibold))
      if change.before == nil { Text(L10n.text("Added to the plan")).foregroundStyle(.secondary) }
      if change.after == nil { Text(L10n.text("Removed from the plan")).foregroundStyle(.secondary) }
      if change.dayChanged {
        LabeledContent(entry.kind.dateTitle, value: WorkbenchFormat.dayLabel(change.before?.day) +
          " → " + WorkbenchFormat.dayLabel(change.after?.day))
      }
      if change.nameChanged {
        LabeledContent(L10n.text("Name"), value: (change.before?.name ?? "—") + " → " + (change.after?.name ?? "—"))
      }
      ForEach(change.changedFields) { field in
        LabeledContent(L10n.text(field.label)) {
          FinancialValue(display(field, value: change.previousValue(field), kind: entry.kind) + " → " +
            display(field, value: change.after?.values[field.id], kind: entry.kind))
        }
      }
      if change.balanceSourceChanged {
        LabeledContent(L10n.text("Balance source")) {
          Text((change.beforeBalanceSource?.label ?? "—") + " → " +
            (change.afterBalanceSource?.label ?? "—"))
        }
      }
      if change.linkedFinancingYearChanged {
        LabeledContent(L10n.text("Referenced financing year"), value:
          (change.before?.values["balanceLookupYear"] ?? "—") + " → " + (change.after?.values["balanceLookupYear"] ?? "—"))
      }
      ForEach(change.cashFlowSourceChanges, id: \.self) { key in
        LabeledContent(L10n.text(key == "amount" ? "Cash-flow source" : "Before-tax cash-flow source"), value:
          (change.before?.cashFlowSource(for: key) ?? "—") + " → " + (change.after?.cashFlowSource(for: key) ?? "—"))
      }
    }
  }

  private func display(_ field: EstateField, value: String?, kind: RealEstateKind) -> String {
    guard let raw = value else { return "—" }
    if let name = kind.choices(for: field.id)?.first(where: { $0.0 == raw })?.1 { return name }
    switch field.style {
    case .number, .signed: return WorkbenchFormat.number(raw)
    case .date: return WorkbenchFormat.dayLabel(raw)
    default: return raw
    }
  }

  private func workbookActuals(_ sheets: [RealEstateSourceSheet]) -> some View {
    let actual = sheets.filter { $0.id.hasSuffix("-Ist") }
    return BookingCard(L10n.text("Workbook actuals preview")) {
      Text(L10n.text("Actuals sheets contain manual amounts, formulas and future values. Review them as source data. Only separately confirmed amounts enter the journal."))
        .font(.caption).foregroundStyle(.secondary)
      if actual.isEmpty {
        Text(L10n.text("The workbook has no actuals sheets.")).foregroundStyle(.secondary)
      } else {
        DisclosureGroup(L10n.text("Review worksheets marked as actuals")) {
          EstateWorkbookSource(sheets: actual, source: property.sourceName ?? "", showsDebtNote: false)
        }
      }
    }
  }

  private func previousForecast(for year: String) -> RealEstateEntry? {
    target?.entries.first { entry in
      entry.kind == .annualPlan && entry.day == year + "-12-31" &&
        (entry.values["workbookKey"] == "annual-" + year || entry.values["source"] == "Jahres-Cashflow")
    }
  }

  private func previousBalance(_ conflict: EstateWorkbookDebtChoice) -> Decimal? {
    previousForecast(for: conflict.year)?.number("balance")
  }

  private func sources(for conflict: EstateWorkbookDebtChoice) -> [EstateWorkbookDebtSource] {
    let defaults = EstateWorkbookDebtSource.workbookChoices
    return priorChoice(conflict) == .manual ? defaults + [.manual] : defaults
  }

  private func priorChoice(_ conflict: EstateWorkbookDebtChoice) -> EstateWorkbookDebtSource? {
    guard let target, let entry = previousForecast(for: conflict.year) else { return nil }
    if let explicit = entry.values["balanceSource"].flatMap(EstateWorkbookDebtSource.init(rawValue:)) {
      return explicit
    }
    let inferred = EstateWorkbookDebtChoice.archived(for: entry, in: target)?.source(for: entry)
    if inferred == .financing || inferred == .manual { return inferred }
    return nil
  }

  private func choice(for conflict: EstateWorkbookDebtChoice) -> EstateWorkbookDebtSource {
    let preference = debtOverrides[conflict.year] ?? defaultDebtSource ?? priorChoice(conflict) ?? .unresolved
    return conflict.supports(preference, manual: previousBalance(conflict)) ? preference : .unresolved
  }

  private var resolvedDraft: RealEstateProperty {
    var draft = property
    guard includeMapped else { draft.entries = []; return draft }
    let byYear = Dictionary(uniqueKeysWithValues: conflicts.map { ($0.year, $0) })
    for index in draft.entries.indices where draft.entries[index].kind == .annualPlan {
      let entry = draft.entries[index]
      let year = String(entry.day.prefix(4))
      if let conflict = byYear[year] {
        draft.entries[index] = conflict.applying(choice(for: conflict), to: entry, manual: previousBalance(conflict))
      } else if let previous = previousForecast(for: year),
        let source = previous.values["balanceSource"].flatMap(EstateWorkbookDebtSource.init(rawValue:)),
        let archived = EstateWorkbookDebtChoice.archived(for: entry, in: property) {
        draft.entries[index] = archived.applying(source, to: entry, manual: previous.number("balance"))
      }
    }
    return draft
  }

  private func validation(_ result: RealEstateProperty) -> String? {
    if saving { return L10n.text("Saving…") }
    if let target, target.currency != property.currency {
      return L10n.text("Choose a property in the workbook currency.")
    }
    if let target, !target.matchesWorkbookProperty(property), !confirmsDifferentProperty {
      return L10n.text("Check the workbook identity and confirm the destination.")
    }
    if target == nil, properties.contains(where: { $0.matchesWorkbookProperty(property) }) {
      return L10n.text("A matching property exists. Select it as the import destination.")
    }
    if target == result { return L10n.text("The workbook plan is already up to date.") }
    if properties.contains(where: { $0.id != result.id && $0.sourceSheets == result.sourceSheets }) {
      return L10n.text("This workbook is already in the portfolio.")
    }
    return nil
  }

  private func submit(_ result: RealEstateProperty) async {
    guard !hidden, validation(result) == nil else { return }
    saving = true
    defer { saving = false }
    do {
      if try await save(result) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

struct EstateWorkbookSource: View {
  let sheets: [RealEstateSourceSheet]
  let source: String
  var showsDebtNote = true
  @State private var sheetID: String? = nil
  @State private var search = ""

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        FinancialContent {
          PanelTitle(L10n.text("Workbook source"), source)
          HStack {
            Picker(L10n.text("Worksheet"), selection: $sheetID) {
              Text(L10n.text("Choose worksheet")).tag(String?.none)
              ForEach(sheets) { Text($0.id).tag(Optional($0.id)) }
            }
            SearchField(placeholder: L10n.text("Search cells"), value: $search, maxWidth: .infinity)
          }
          if let selected = sheets.first(where: { $0.id == sheetID }) {
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(selected.rows.filter(matches)) { row in
                  Text(row.cells.sorted(by: { $0.key < $1.key }).map { $0.key + ": " + $0.value }
                    .joined(separator: "   ·   "))
                    .textSelection(.enabled)
                  Divider()
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 220)
          }
          if showsDebtNote && sheets.contains(where: { $0.id == "Finanzierungsplan" })
            && sheets.contains(where: { $0.id == "Jahres-Cashflow" }) {
            Label(L10n.text("Compare loan balances across the two source sheets. Cash-flow balances enter the forecast only."),
              systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func matches(_ row: RealEstateSourceRow) -> Bool {
    search.isEmpty || row.cells.contains { $0.key.localizedCaseInsensitiveContains(search)
      || $0.value.localizedCaseInsensitiveContains(search) }
  }
}

