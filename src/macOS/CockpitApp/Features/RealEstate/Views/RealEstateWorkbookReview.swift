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

  var body: some View {
    let incoming = importedProperty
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
    return BookingCard(L10n.text("Recognized planning amounts")) {
      valueLine("Purchase price", purchase?.number("amount"), incoming.currency)
      valueLine("Closing costs", purchase?.number("fees"), incoming.currency)
      valueLine("Total investment",
        purchase?.number("amount").flatMap { amount in purchase?.number("fees").map { amount + $0 } }, incoming.currency)
      valueLine("Planned financing", loanAmounts.isEmpty ? nil : loanAmounts.reduce(0, +), incoming.currency)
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
          FinancialValue(display(field, value: change.before?.values[field.id], kind: entry.kind) + " → " +
            display(field, value: change.after?.values[field.id], kind: entry.kind))
        }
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
          EstateWorkbookSource(sheets: actual, source: property.sourceName ?? "")
        }
      }
    }
  }

  private var importedProperty: RealEstateProperty {
    var result = property
    if !includeMapped { result.entries = [] }
    return result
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
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func matches(_ row: RealEstateSourceRow) -> Bool {
    search.isEmpty || row.cells.contains { $0.key.localizedCaseInsensitiveContains(search)
      || $0.value.localizedCaseInsensitiveContains(search) }
  }
}

