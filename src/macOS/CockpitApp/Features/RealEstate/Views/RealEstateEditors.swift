import AppCharts
import AppContracts
import AppKit
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct PropertyEditor: View {
  @State var property: RealEstateProperty
  let new: Bool
  let hasHistory: Bool
  let originalStatus: RealEstateStatus
  let save: (RealEstateProperty) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false

  var body: some View {
    BookingEditorLayout(
      title: new ? L10n.text("Add property") : L10n.text("Edit property"),
      symbol: "house", validation: saving ? L10n.text("Saving…") : nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() },
      submit: { Task { await submit() } }, submitAndNew: nil, showsValidationSuccess: false,
      contentHeight: 475, width: 780
    ) {
      VStack(alignment: .leading, spacing: 14) {
        WorkbenchColumns(minimumPrimaryWidth: 320, secondaryWidth: 345) {
          BookingCard(L10n.text("Property details")) {
            BookingField(L10n.text("Name")) { TextField(L10n.text("Name"), text: $property.name) }
            BookingField(L10n.text("Address")) { TextField(L10n.text("Address"), text: $property.address) }
            BookingField(L10n.text("Type")) { TextField(L10n.text("Type"), text: $property.category) }
          }
          BookingCard(L10n.text("Holding status")) {
            BookingField(L10n.text("Status")) {
              Picker(L10n.text("Status"), selection: $property.status) {
                ForEach(RealEstateStatus.allCases, id: \.self) { Text($0.title).tag($0) }
              }
            }
            BookingField(L10n.text("Currency")) {
              TextField(L10n.text("Currency"), text: $property.currency).disabled(hasHistory)
            }
            BookingField(L10n.text("Ownership (%)")) {
              TextField(L10n.text("Ownership (%)"), text: $property.sharePercent)
            }
            Toggle(L10n.text("Debt-free confirmed"), isOn: $property.debtFree)
            if property.status == .planning || property.plannedConstructionEnd != nil {
              BookingField(L10n.text("Planned completion")) {
                TextField(L10n.text("Planned completion"), text: Binding(
                  get: { property.constructionCompletionDay ?? property.plannedConstructionEnd ?? "" },
                  set: { property.constructionCompletionDay = $0 }
                ), prompt: Text("YYYY-MM-DD"))
              }
            }
          }
        }
        BookingField(L10n.text("Note")) {
          TextField(L10n.text("Note"), text: $property.note, axis: .vertical)
        }
      }.disabled(saving)
    }
    .interactiveDismissDisabled(saving)
  }

  private func submit() async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    do {
      var draft = property
      draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !draft.name.isEmpty else { throw EstateInputError(L10n.text("Enter a name.")) }
      draft.currency = draft.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      guard Locale.Currency.isoCurrencies.contains(where: { $0.identifier == draft.currency }) else {
        throw EstateInputError(L10n.text("Enter a valid ISO currency code."))
      }
      draft.sharePercent = try WorkbenchFormat.localizedDecimal(draft.sharePercent, label: L10n.text("Ownership (%)"))
      draft.constructionCompletionDay = try EstateField("completion", "Planned completion", .date)
        .normalized(draft.constructionCompletionDay ?? "")
      guard draft.fraction > 0 && draft.fraction <= 1 else {
        throw EstateInputError(L10n.text("Ownership must be greater than zero and at most 100%."))
      }
      guard draft.status != .sold || draft.entries.contains(where: { $0.kind == .sale && !$0.planned })
      else { throw EstateInputError(L10n.text("Record a sale before marking the property as sold.")) }
      if draft.status == .archived {
        if draft.archivedOn == nil && [.owned, .sold].contains(originalStatus) {
          draft.archivedOn = WorkbenchFormat.iso(.now)
        }
      } else {
        draft.archivedOn = nil
      }
      if try await save(draft) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

struct EstateEntryChoices {
  let properties: [RealEstateProperty]
  let preferredLoanID: UUID?
  let kinds: [RealEstateKind]
  let draft: (RealEstateKind, RealEstateProperty, UUID?, String) -> RealEstateEntry
}

enum EstateJournalEditorMode: Equatable {
  case choose, ready
}

struct EstateEntryEditor: View {
  @State var entry: RealEstateEntry
  @State var property: RealEstateProperty
  let document: PortfolioDocument
  var reportStamp: DocumentStamp? = nil
  var isNew = false
  var confirmingLoan = false
  var choices: EstateEntryChoices? = nil
  var cashContext: EstateCashPaymentContext? = nil
  var journalMode: EstateJournalEditorMode? = nil
  var saveBatch: (([RealEstateEntry]) async throws -> Bool)? = nil
  let save: (RealEstateEntry, RealEstateProperty, Bool) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false
  @State private var milestoneDrafts: [RealEstateEntry] = []
  @State private var loaded = false
  @State private var choseJournalKind = false
  @State private var choseJournalProperty = false
  @State private var journalLinkChoice: Bool?

  private var journalDate: String { WorkbenchFormat.iso(.now) }

  private var detailedEditor: Bool {
    [.acquisition, .loan, .refinance, .milestone, .expense].contains(entry.kind)
  }

  private var isLoanEntry: Bool { RealEstateSection.financing.kinds.contains(entry.kind) }
  private var journalKindReady: Bool { journalMode != .choose || choseJournalKind }
  private var journalPropertyReady: Bool {
    journalMode != .choose || (choices?.properties.count ?? 0) < 2 || choseJournalProperty
  }
  private var journalWantsAccount: Bool { journalLinkChoice ?? (entry.transactionID != nil) }
  private var journalCanLink: Bool { entry.kind.isCashFlow && !entry.planned }

  private var formValidation: String? {
    if saving { return L10n.text("Saving…") }
    if !journalKindReady { return L10n.text("Choose a booking type.") }
    if !journalPropertyReady { return L10n.text("Choose a property.") }
    if journalMode != nil && journalCanLink && journalWantsAccount && entry.transactionID == nil {
      return L10n.text("Choose an account transaction.")
    }
    guard detailedEditor || isLoanEntry || cashContext != nil || journalMode != nil else { return nil }
    do {
      _ = try RealEstateStore.normalize(entry, in: property, document: document)
      return nil
    } catch { return error.localizedDescription }
  }

  private var normalized: RealEstateEntry? {
    try? RealEstateStore.normalize(entry, in: property, document: document)
  }

  private var normalizedWithoutLink: RealEstateEntry? {
    var draft = entry
    draft.transactionID = nil
    return try? RealEstateStore.normalize(draft, in: property, document: document)
  }

  private var actionTitle: String {
    switch entry.kind {
    case .acquisition: L10n.text("Save acquisition")
    case .loan, .refinance: L10n.text("Save loan")
    case .milestone: L10n.text("Save payment schedule")
    default: L10n.text("Save")
    }
  }

  private var candidates: [PortfolioCore.Transaction] {
    let used = Set((document.realEstate ?? []).flatMap(\.entries)
      .filter { $0.id != entry.id }.compactMap(\.transactionID))
    let matchesAmount = cashContext != nil || journalMode != nil
    let unlinked = matchesAmount ? normalizedWithoutLink : nil
    let matching = document.transactions.filter { tx in
      tx.ownerType == "account" && tx.currency == property.currency && tx.date.prefix(10) == entry.day
        && !used.contains(tx.id) && (!matchesAmount || matchesCashPayment(tx, draft: unlinked))
    }
    if journalMode == nil, let selected = entry.transactionID,
      !matching.contains(where: { $0.id == selected }),
      let old = document.transactions.first(where: { $0.id == selected }) { return matching + [old] }
    return matching
  }

  private func matchesCashPayment(_ transaction: PortfolioCore.Transaction, draft: RealEstateEntry?) -> Bool {
    guard var draft else { return false }
    draft.transactionID = transaction.id
    return draft.hasCurrentLink(in: document, currency: property.currency)
  }

  var body: some View {
    let grouped = entry.kind.fields
    let accounting = grouped.filter { $0.style == .number || $0.style == .signed || $0.style == .direction }
    let details = grouped.filter { field in !accounting.contains { $0.id == field.id } }
    let paymentEditor = cashContext != nil
    let journalEditor = journalMode != nil
    let title = paymentEditor ? entry.kind.paymentEditorTitle : entry.kind.loanEditorTitle
    BookingEditorLayout(
      title: journalEditor ? L10n.text(isNew ? "Record Transaction" : "Edit transaction")
        : isNew ? title : L10n.text("Edit %@", entry.kind.title),
      subtitle: journalEditor && !journalPropertyReady ? L10n.text("Property journal") : editorSubtitle,
      symbol: journalEditor || paymentEditor ? "receipt" : isLoanEntry ? "building.columns" : entry.kind.isCashFlow ? "receipt" : "house",
      validation: formValidation, error: error,
      actionTitle: actionTitle, cancel: { dismiss() },
      submit: { Task { await submit(andNew: false) } },
      submitAndNew: isNew && (entry.kind.isCashFlow || paymentEditor || journalEditor) ? { Task { await submit(andNew: true) } } : nil,
      showsValidationSuccess: false, usesSolidPrimaryAction: detailedEditor || isLoanEntry || paymentEditor || journalEditor,
      contentHeight: isLoanEntry || paymentEditor || journalEditor ? 570 : detailedEditor ? 625 : 535,
      width: journalEditor ? 760 : isLoanEntry || paymentEditor ? 810 : detailedEditor ? 925 : accounting.isEmpty ? 615 : 840,
      footerLeading: journalEditor && journalKindReady && journalPropertyReady ? AnyView(journalAmount) : nil
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if detailedEditor && !isLoanEntry && !paymentEditor && !journalEditor {
          Text(L10n.text("Amounts in %@. Percentages and time periods are labeled at the relevant field.", property.currency))
            .font(.caption).foregroundStyle(.secondary)
        }
        if journalEditor {
          journalBookingEditor(grouped)
        } else if let cashContext {
          cashPaymentEditor(grouped, context: cashContext)
        } else if entry.kind == .acquisition {
          acquisitionEditor(grouped)
        } else if isLoanEntry {
          financingEditor(grouped)
        } else if entry.kind == .milestone {
          milestoneEditor(grouped)
        } else if entry.kind == .expense {
          expenseEditor(grouped)
        } else if accounting.isEmpty {
          BookingCard(L10n.text("Details")) { detailFields(details) }
        } else {
          WorkbenchColumns(minimumPrimaryWidth: 320, secondaryWidth: 360) {
            BookingCard(entry.kind.isCashFlow ? L10n.text("Booking details") : L10n.text("Details")) {
              detailFields(details)
            }
            BookingCard(entry.kind.isCashFlow ? L10n.text("Settlement") : L10n.text("Amounts and terms")) {
              ForEach(accounting) { fieldView($0) }
              if let normalized = try? RealEstateStore.normalize(entry, in: property, document: document),
                let amount = normalized.cashAmount {
                Divider()
                LabeledContent(L10n.text("Total")) { FinancialValue(estateMoney(amount, property.currency)) }
                settlementPreview(normalized)
              }
            }
          }
        }
        if journalEditor {
          if journalKindReady && journalPropertyReady { journalAdditionalDetails(grouped) }
        } else if paymentEditor {
          cashPaymentNotes(grouped)
        } else if isLoanEntry {
          loanNotes(grouped)
        } else if [.acquisition, .milestone].contains(entry.kind) {
          DisclosureGroup(L10n.text("Notes and sources")) {
            VStack(alignment: .leading, spacing: 10) {
              fields(grouped, ["source"])
              noteField
            }.padding(.top, 8)
          }
        } else { noteField }
      }.disabled(saving)
    }
    .labeledContentStyle(EstateReportValueStyle())
    .onAppear {
      guard !loaded else { return }
      loaded = true
      if entry.kind == .milestone {
        milestoneDrafts = property.entries.filter { $0.kind == .milestone && $0.planned && $0.id != entry.id }
          .sorted { $0.day < $1.day }
      }
      if detailedEditor || isLoanEntry || paymentEditor || journalEditor {
        for field in entry.kind.fields where field.style == .number || field.style == .signed {
          if let amount = entry.number(field.id) { entry.values[field.id] = field.formattedInput(amount) }
        }
      }
    }
    .onChange(of: entry.kind) { _, _ in error = nil }
    .interactiveDismissDisabled(saving)
  }


  private var noteField: some View {
    BookingField(L10n.text("Note")) {
      TextField(L10n.text("Note"), text: value("note"), axis: .vertical)
    }
  }

  private func previewAmount(_ title: String, _ amount: Decimal?) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text(title)).font(.subheadline).foregroundStyle(.secondary)
      FinancialValue(estateMoney(amount, property.currency)).font(.title2.weight(.semibold)).monospacedDigit()
    }.padding(.vertical, 3)
  }

  private func fields(_ all: [EstateField], _ ids: [String]) -> some View {
    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 10) {
      ForEach(ids.compactMap { id in all.first { $0.id == id } }) { fieldView($0) }
    }
  }

  private func replacing(_ draft: RealEstateEntry) -> RealEstateProperty {
    var copy = property
    copy.entries.removeAll { $0.id == draft.id }
    copy.entries.append(draft)
    if draft.kind == .acquisition { copy.constructionCompletionDay = draft.values["completion"] }
    return copy
  }

  @Environment(\.previewsReportLoading) private var previewsLoading

  private func projectionPreview<Content: View>(_ draft: RealEstateEntry, at day: String, horizon: Int,
    @ViewBuilder content: @escaping (RealEstateProjection?, Bool) -> Content
  ) -> some View {
    let stamp = reportStamp ?? DocumentStamp(identity: property.id, revision: 0)
    let key = EstateEditorPreviewRequest(report: .init(document: stamp, day: day, propertyID: property.id),
      horizon: horizon, entries: [EstateEditorPreviewRequest.Entry(draft)])
    let input = replacing(draft)
    return EstateCalculatedReport(key: key, document: stamp, interval: "Loan editor forecast", calculate: { [document] in
      input.projection(in: document, at: day, horizon: horizon)
    }) { phase in
      if previewsLoading { content(nil, true) }
      else if let error = phase.error { EstateReportError(message: error) }
      else { content(phase.value, phase.isLoading) }
    }
  }

  private var editorSubtitle: String {
    guard isLoanEntry, let loan = property.entries.first(where: { $0.id == entry.relatedID }) else {
      return property.name
    }
    return loan.name + " · " + property.name
  }

  private func changeRecordDraft(_ kind: RealEstateKind, owner: RealEstateProperty) {
    guard let choices else { return }
    var draft = choices.draft(kind, owner, entry.relatedID ?? choices.preferredLoanID, entry.day)
    draft.planned = entry.planned
    if kind.relationKind == nil || !owner.entries.contains(where: { $0.id == draft.relatedID && draft.acceptsRelation($0) }) {
      draft.relatedID = nil
    }
    property = owner
    entry = draft
    error = nil
  }

  private func changeJournalDraft(_ kind: RealEstateKind, owner: RealEstateProperty) {
    guard let choices else { return }
    let sameKind = entry.kind == kind && journalKindReady
    var draft = choices.draft(kind, owner, entry.relatedID, entry.day)
    if sameKind {
      draft.values.merge(entry.values) { _, current in current }
      draft.values["milestoneID"] = nil
      draft.name = entry.name
    }
    draft.planned = kind.alwaysPlanned || (!entry.kind.alwaysPlanned && entry.planned && kind != .taxPayment)
    if let relation = owner.entries.first(where: { $0.id == draft.relatedID }), !draft.acceptsRelation(relation) {
      draft.relatedID = nil
    }
    property = owner
    entry = draft
    journalLinkChoice = nil
    error = nil
  }

  private func journalBookingEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 350, secondaryWidth: 300) {
      BookingCard(L10n.text("Booking data")) {
        journalKindField
        journalPropertyField
        dateField
        if journalKindReady && journalPropertyReady {
          relationField
          propertyPaymentReferences
          let primary = all.filter(journalPrimaryField)
          let amounts = primary.filter { Self.journalAmountFields.contains($0.id) }
          if amounts.count == 1, let field = amounts.first {
            fieldView(field)
          } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10, alignment: .topLeading)],
              alignment: .leading, spacing: 10) {
              ForEach(amounts) { fieldView($0) }
            }
          }
          ForEach(primary.filter { !Self.journalAmountFields.contains($0.id) }) { fieldView($0) }
        }
      }
      VStack {
        if journalKindReady && journalPropertyReady {
          BookingCard(L10n.text(journalCanLink ? "Account assignment" : "Status")) {
            if journalCanLink { journalPaymentLink }
            if entry.kind.alwaysPlanned {
              Text(L10n.text("Recurring template")).foregroundStyle(.secondary)
            } else if entry.kind != .taxPayment { statusField }
          }
        }
      }
    }
  }

  private var journalKindField: some View {
    BookingField(L10n.text("Booking type")) {
      if choices == nil {
        Text(entry.kind.title).accessibilityLabel(L10n.text("Booking type")).accessibilityValue(entry.kind.title)
      } else {
        Picker(L10n.text("Booking type"), selection: Binding<RealEstateKind?>(get: {
          journalKindReady ? entry.kind : nil
        }, set: { kind in
          guard let kind else { return }
          changeJournalDraft(kind, owner: property)
          choseJournalKind = true
        })) {
          if !journalKindReady { Text(L10n.text("Choose booking type")).tag(RealEstateKind?.none) }
          journalTypeOptions("Rent and property", [.rent, .expense, .refund, .settlement])
          journalTypeOptions("Financing and construction", [.payment, .payoff, .draw, .constructionInterest, .purchasePayment])
          journalTypeOptions("Other booking types", [.reserve, .taxPayment, .recurring])
        }
      }
    }
  }

  private func journalTypeOptions(_ title: String, _ kinds: [RealEstateKind]) -> some View {
    Section(L10n.text(title)) {
      ForEach(kinds, id: \.self) { kind in Text(kind.title).tag(Optional(kind)) }
    }
  }

  private var journalPropertyField: some View {
    BookingField(L10n.text("Property")) {
      if let owners = choices?.properties, owners.count > 1 {
        Picker(L10n.text("Property"), selection: Binding<UUID?>(get: {
          journalPropertyReady ? property.id : nil
        }, set: { id in
          guard let owner = owners.first(where: { $0.id == id }) else { return }
          if owner.id != property.id { changeJournalDraft(entry.kind, owner: owner) }
          choseJournalProperty = true
        })) {
          if !journalPropertyReady { Text(L10n.text("Choose property")).tag(UUID?.none) }
          ForEach(owners) { Text($0.name).tag(Optional($0.id)) }
        }
      } else {
        Text(property.name).accessibilityLabel(L10n.text("Property")).accessibilityValue(property.name)
      }
    }
  }

  private static let journalAmountFields: Set<String> = ["amount", "interest", "fees", "utilities", "parking"]

  private func journalPrimaryField(_ field: EstateField) -> Bool {
    if Self.journalAmountFields.contains(field.id) || ["period", "direction", "taxYear", "interval"].contains(field.id) {
      return true
    }
    return entry.kind == .constructionInterest && field.id == "category"
  }

  private func journalAdditionalDetails(_ all: [EstateField]) -> some View {
    DisclosureGroup(L10n.text("Additional details")) {
      VStack(alignment: .leading, spacing: 10) {
        nameField
        ForEach(all.filter { !journalPrimaryField($0) }) { fieldView($0) }
        if !all.contains(where: { $0.id == "source" }) {
          BookingField(L10n.text("Source")) { TextField(L10n.text("Source"), text: value("source")) }
        }
        noteField
      }.padding(.top, 8)
    }.padding(.horizontal, 4)
  }

  private var journalPaymentLink: some View {
    VStack(alignment: .leading, spacing: 10) {
      Picker(L10n.text("Account assignment"), selection: Binding(get: { journalWantsAccount }, set: { links in
        journalLinkChoice = links
        if !links { entry.transactionID = nil }
        error = nil
      })) {
        Text(L10n.text("Property journal only")).tag(false)
        Text(L10n.text("Link existing account transaction")).tag(true)
      }.pickerStyle(.radioGroup).labelsHidden()
      if journalWantsAccount { journalAccountPicker }
    }
  }

  private var journalAccountPicker: some View {
    let payments = candidates
    let outdated = entry.transactionID.map { id in !payments.contains { $0.id == id } } ?? false
    return VStack(alignment: .leading, spacing: 8) {
      if outdated {
        Label(L10n.text("Review payment link"), systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(WorkbenchStyle.gold)
      }
      BookingField(L10n.text("Account transaction")) {
        Picker(L10n.text("Account transaction"), selection: $entry.transactionID) {
          Text(L10n.text("Choose account transaction")).tag(String?.none)
          if outdated, let id = entry.transactionID {
            Text(L10n.text("Previous assignment")).tag(Optional(id))
          }
          ForEach(payments) { payment in Text(transactionLabel(payment)).tag(Optional(payment.id)) }
        }
      }
      if payments.isEmpty {
        Text(L10n.text("Matching account transactions use the same date, amount and currency."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var journalAmount: some View {
    let draft = normalizedWithoutLink
    let amount = draft?.cashAmount ?? draft?.reserveCashAmount ?? draft?.number("amount")
    return VStack(alignment: .leading, spacing: 3) {
      Text(L10n.text(entry.kind.alwaysPlanned ? "Template amount" : "Total payment"))
        .font(.caption).foregroundStyle(.secondary)
      FinancialValue(estateMoney(amount, property.currency)).font(.headline).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }

  @ViewBuilder private var entryTypeField: some View {
    if let choices {
      let title = L10n.text(cashContext == nil ? "Record type" : "Booking type")
      BookingField(title) {
        Picker(title, selection: Binding(get: { entry.kind }, set: { changeRecordDraft($0, owner: property) })) {
          ForEach(choices.kinds, id: \.self) { kind in
            Text(kind == .loan ? L10n.text("Loan agreement")
              : kind == .balance ? L10n.text("Loan balance reconciliation") : kind.title).tag(kind)
          }
        }
      }
    }
  }

  @ViewBuilder private var entryPropertyField: some View {
    if let owners = choices?.properties, owners.count > 1 {
      BookingField(L10n.text("Property")) {
        Picker(L10n.text("Property"), selection: Binding(get: { property.id }, set: { id in
          if let owner = owners.first(where: { $0.id == id }) { changeRecordDraft(entry.kind, owner: owner) }
        })) {
          ForEach(owners) { Text($0.name).tag($0.id) }
        }
      }
    }
  }

  private func cashPaymentEditor(_ all: [EstateField], context: EstateCashPaymentContext) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      entryTypeField
      WorkbenchColumns(minimumPrimaryWidth: 340, secondaryWidth: 340) {
        BookingCard(L10n.text("Assignment")) {
          entryPropertyField
          dateField
          relationField
          if entry.kind == .expense || entry.kind == .refund { nameField }
          if entry.kind == .rent || entry.kind == .settlement, let period = all.first(where: { $0.id == "period" }) {
            fieldView(period)
          }
          if entry.kind == .constructionInterest, let category = all.first(where: { $0.id == "category" }) {
            fieldView(category)
          }
          if entry.planned { statusField }
        }
        BookingCard(L10n.text("Amount and effect")) {
          if let amount = all.first { fieldView(amount) }
          if entry.kind == .rent { fields(all, ["utilities", "parking"]) }
          if entry.kind == .payment { fields(all, ["interest", "fees"]) }
          if entry.kind == .reserve || entry.kind == .settlement { cashDirection }
          cashPaymentPreview(context)
        }
      }
    }
  }

  private var cashDirection: some View {
    let reserve = entry.kind == .reserve
    let title = L10n.text("Direction")
    return BookingField(title) {
      Picker(title, selection: Binding(get: { entry.values["direction"] ?? "receipt" },
        set: { entry.values["direction"] = $0 })) {
        Text(L10n.text(reserve ? "Contribution to reserves" : "Receive additional payment")).tag("receipt")
        Text(L10n.text(reserve ? "Withdrawal from reserves" : "Pay out credit")).tag("refund")
      }
    }
  }

  private func cashPaymentNotes(_ all: [EstateField]) -> some View {
    DisclosureGroup(L10n.text(entry.kind.isCashFlow && !entry.planned ? "Account transaction and note" : "Notes and sources")) {
      VStack(alignment: .leading, spacing: 8) {
        paymentLinkFields(showHint: false)
        if entry.kind != .expense && entry.kind != .refund { nameField }
        if let source = all.first(where: { $0.id == "source" }) { fieldView(source) }
        if entry.kind == .expense { fields(all, ["category", "eligible", "reserve"]) }
        if entry.kind == .settlement { fields(all, ["eligible", "advance"]) }
        noteField
      }.padding(.top, 8)
    }
  }

  private func cashPaymentPreview(_ context: EstateCashPaymentContext) -> some View {
    let draft = normalized
    let amount = draft.flatMap { $0.cashAmount ?? $0.reserveCashAmount }
    return VStack(alignment: .leading, spacing: 9) {
      Divider()
      valueLine("Total payment", amount, property.currency)
      if let draft, !draft.planned, let period = context.window.period(for: draft.day, reportingDay: context.reportingDay) {
        cashResultPreview(draft, period: period, propertyID: context.propertyID)
      } else if entry.planned || entry.day > context.reportingDay {
        Text(L10n.text(entry.planned ? "Planned entry" : "Payment is after the reporting date"))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func cashResultPreview(_ draft: RealEstateEntry, period: EstateCashPeriod, propertyID: UUID?) -> some View {
    let stamp = reportStamp ?? DocumentStamp(identity: property.id, revision: 0)
    let key = EstateEditorPreviewRequest(report: .init(document: stamp, day: period.end, from: period.start,
      propertyID: property.id), horizon: 0, entries: [.init(draft)])
    let owner = property
    return EstateCalculatedReport(key: key, document: stamp, interval: "Cash flow after booking", calculate: { [document] in
      var movements = (document.realEstate ?? []).filter { propertyID == nil || $0.id == propertyID }.flatMap { property in
        property.entries.filter { $0.id != draft.id && period.contains($0.day)
          && ($0.isRecordedOperatingPayment || (draft.kind == .reserve && $0.kind == .reserve && !$0.planned))
        }.map { RealEstateMovement(entry: $0, property: property) }
      }
      movements.append(RealEstateMovement(entry: draft, property: owner))
      return RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 0,
        includeReserves: draft.kind == .reserve)[""] ?? nil
    }) { phase in
      let totals = phase.value ?? nil
      valueLine(draft.kind == .reserve ? "Cash flow after reserves" : "Cash flow after booking",
        totals.map { $0.net + (draft.kind == .reserve ? $0.reserveMovements : 0) }, document.baseCurrency,
        loading: phase.isLoading)
      Text(period.key.count == 4 ? period.interval : period.title).font(.caption).foregroundStyle(.secondary)
      if phase.error != nil || (!phase.isLoading && totals == nil) {
        Text(L10n.text("Some values are unavailable")).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func financingEditor(_ all: [EstateField]) -> some View {
    let terms = entry.kind == .loan || entry.kind == .refinance
    return VStack(alignment: .leading, spacing: 12) {
      entryTypeField
      WorkbenchColumns(minimumPrimaryWidth: 340, secondaryWidth: 340) {
        BookingCard(L10n.text(entry.kind == .loan ? "Loan agreement" : "Assignment")) {
          entryPropertyField
          if entry.kind == .loan { nameField }
          else { relationField }
          HStack(alignment: .top, spacing: 14) { dateField; statusField }
          if entry.kind == .loan {
            BookingField(L10n.text("Debt tracking")) {
              Picker(L10n.text("Debt tracking"), selection: $entry.tracksLoanFromStart) {
                Text(L10n.text("From first disbursement")).tag(true)
                Text(L10n.text("From statement balance")).tag(false)
              }
            }
            if !entry.tracksLoanFromStart {
              Text(L10n.text("Use a statement balance for an existing loan or to reconcile its recorded balance."))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          if entry.kind == .draw {
            referencePicker("milestoneID", title: L10n.text("Construction milestone"),
              rows: property.entries.filter { $0.kind == .milestone })
          }
          paymentLinkFields(showHint: false)
        }
        if terms {
          BookingCard(L10n.text(entry.kind == .loan ? "Loan terms" : "New loan terms")) {
            if let amount = all.first { fieldView(amount) }
            fields(all, ["rate", "monthly"])
            if let fixed = all.first(where: { $0.id == "fixedUntil" }) { fieldView(fixed) }
            DisclosureGroup(L10n.text("Additional loan terms")) {
              fields(all, ["initial", "repaymentStart", "fixedYears", "years", "interestOnly",
                "commitmentFreeMonths", "commitmentRate"]).padding(.top, 8)
            }
            if entry.kind == .refinance {
              Text(L10n.text("Record related payments separately.")).font(.caption).foregroundStyle(.secondary)
            }
          DisclosureGroup(L10n.text("Planning impact")) {
            if let draft = normalized {
              projectionPreview(draft, at: journalDate, horizon: 5) { plan, loading in
                let year = plan?.years.first { $0.id >= String(journalDate.prefix(4)) }
                valueLine("Outstanding debt", year?.debt, property.currency, loading: loading)
                valueLine("Interest", year?.interest, property.currency, loading: loading)
                if let year { estateValueLine("Year", year.id) }
              }.padding(.top, 8)
            } else { validationPrompt }
          }
          }
        } else {
          BookingCard(L10n.text(entry.kind == .balance ? "Bank statement" : "Amount and effect")) {
            if let amount = all.first { fieldView(amount) }
            if [.payment, .payoff].contains(entry.kind) { fields(all, ["interest", "fees"]) }
            loanMovementPreview
          }
        }
      }
    }
  }

  private func loanNotes(_ all: [EstateField]) -> some View {
    DisclosureGroup(L10n.text(entry.kind == .loan ? "Notes and sources" : "Name, source and note")) {
      VStack(alignment: .leading, spacing: 10) {
        if entry.kind != .loan { nameField }
        if let source = all.first(where: { $0.id == "source" }) { fieldView(source) }
        noteField
      }.padding(.top, 8)
    }
  }

  @ViewBuilder private var loanMovementPreview: some View {
    if let loan = property.entries.first(where: { $0.id == entry.relatedID && $0.kind == .loan }) {
      var previous = property
      let _ = previous.entries.removeAll { $0.id == entry.id }
      let current = previous.observedLoanBalance(for: loan, through: entry.day, in: document)
      let draft = normalized
      let after = draft.flatMap { $0.planned ? nil : replacing($0) }
      let currency = property.currency
      if entry.kind == .payoff, let current, current > 0 {
        Button(L10n.text("Use recorded outstanding debt")) {
          entry.values["amount"] = WorkbenchFormat.number(NSDecimalNumber(decimal: current).stringValue)
        }.estateActionStyle()
      }
      Divider()
      if entry.kind == .balance {
        valueLine("Previous balance", current, currency)
        valueLine("Balance difference", draft.flatMap { $0.number("amount") }.flatMap { amount in current.map { amount - $0 } }, currency)
        Text(L10n.text("Enter the statement balance as of the end of this date. Later disbursements and principal repayments update it."))
          .font(.caption).foregroundStyle(.secondary)
      } else if entry.kind == .draw {
        valueLine("Available before disbursement", previous.remainingCredit(for: loan, through: entry.day, in: document), currency)
        valueLine("Available after disbursement", after?.remainingCredit(for: loan, through: entry.day, in: document), currency)
      } else {
        valueLine("Total payment", draft?.cashAmount.map { abs($0) }, currency)
        valueLine("Previous balance", current, currency)
        valueLine("Outstanding debt after payment", after?.observedLoanBalance(for: loan, through: entry.day, in: document), currency)
      }
      if entry.planned {
        Text(L10n.text("Planned entry")).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func acquisitionEditor(_ all: [EstateField]) -> some View {
    let prices = ["unitPrice", "parkingPrice"]
    let fees = ["transferTax", "notary", "registry", "broker", "otherClosing"]
    return WorkbenchColumns(minimumPrimaryWidth: 435, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Purchase price")) {
          if !prices.contains(where: { entry.values[$0]?.isEmpty == false }) { fields(all, ["amount"]) }
          fields(all, prices)
          Divider()
          detailFields([])
          fields(all, ["completion", "drawMethod"])
          if let handover = property.handoverDay {
            LabeledContent(L10n.text("Handover date"), value: WorkbenchFormat.dayLabel(handover))
          }
        }
        BookingCard(L10n.text("Closing costs")) {
          if !fees.contains(where: { entry.values[$0]?.isEmpty == false }) { fields(all, ["fees"]) }
          fields(all, fees)
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Total investment")) {
          if let draft = normalized {
            previewAmount("Purchase including closing costs", draft.number("amount").map { $0 + (draft.number("fees") ?? 0) })
            valueLine("Purchase price", draft.number("amount"), property.currency)
            valueLine("Closing costs", draft.number("fees"), property.currency)
          } else { validationPrompt }
        }
      }
    }
  }

  private func milestoneEditor(_ all: [EstateField]) -> some View {
    let normalizedRows = ([entry] + milestoneDrafts).compactMap { draft in
      try? RealEstateStore.normalize(draft, in: property, document: document)
    }
    let purchase = property.entries.filter { $0.kind == .acquisition }.min { $0.day < $1.day }
    let price = purchase?.number("amount")
    let amounts = normalizedRows.compactMap { item in
      item.number("rate").flatMap { rate in price.map { $0 * rate / 100 } } ?? item.number("amount")
    }
    let total: Decimal? = amounts.count == milestoneDrafts.count + 1 ? amounts.reduce(0, +) : nil
    let completion = property.plannedConstructionEnd
    return WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 315) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Payment amount and due date")) {
          detailFields([])
          fields(all, ["rate", "amount", "status"])
        }
        if !milestoneDrafts.isEmpty {
          BookingCard(L10n.text("Other scheduled installments")) {
            ForEach($milestoneDrafts) { $draft in
              Text(draft.name).font(.subheadline.weight(.semibold))
              HStack(alignment: .top, spacing: 10) {
                BookingField(L10n.text("Due date")) {
                  DatePicker(L10n.text("Due date"), selection: Binding(
                    get: { WorkbenchFormat.day(draft.day) ?? .now },
                    set: { draft.day = WorkbenchFormat.iso($0) }), displayedComponents: .date)
                }
                BookingField(L10n.text("Share of disbursement (%)")) {
                  TextField("%", text: Binding(get: { draft.values["rate"] ?? "" },
                    set: { draft.values["rate"] = $0 })).monospacedDigit()
                }
                BookingField(L10n.text("Expected disbursement")) {
                  TextField(property.currency, text: Binding(get: { draft.values["amount"] ?? "" },
                    set: { draft.values["amount"] = $0 })).monospacedDigit()
                }
              }
              Divider()
            }
          }
        }
      }

      BookingCard(L10n.text("Payment schedule")) {
        previewAmount("Scheduled installments", total)
        Divider()
        valueLine("Purchase price", price, property.currency)
        if let price, let total {
          valueLine("Difference from purchase price", total - price, property.currency)
        }
        if let completion {
          LabeledContent(L10n.text("Planned completion"), value: WorkbenchFormat.dayLabel(completion))
          ForEach(normalizedRows.filter { $0.day > completion }) { item in
            Label(item.name + " · " + L10n.text("Payment date is after planned completion."),
              systemImage: "exclamationmark.triangle").foregroundStyle(WorkbenchStyle.gold)
          }
        }
      }
    }
  }

  private func expenseEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 315) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Booking details")) {
          detailFields([])
          fields(all, ["category", "amount", "eligible", "reserve"])
        }
      }

      BookingCard(L10n.text("Monthly reconciliation")) {
        LabeledContent(L10n.text("Month"), value: estateMonthLabel(entry.day))
        if let draft = normalized {
          valueLine("Amount", draft.number("amount"), property.currency)
          settlementPreview(draft)
        } else { validationPrompt }
        Text(L10n.text("The comparison uses confirmed property payments in the selected reporting month."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var validationPrompt: some View {
    Text(L10n.text("Complete the required fields.")).font(.caption).foregroundStyle(.secondary)
  }

  @ViewBuilder private func settlementPreview(_ draft: RealEstateEntry) -> some View {
    let rows = {
      var copy = property
      copy.entries.removeAll { $0.id == draft.id }
      copy.entries.append(draft)
      return copy
    }()
    if !draft.planned && draft.kind == .rent, let lease = draft.relatedID {
      let month = draft.values["period"] ?? String(draft.day.prefix(7))
      if let due = RealEstateRentPosition.monthly(month, through: draft.day, property: rows, in: document)
        .first(where: { $0.lease.id == lease }) {
        valueLine("Remaining rent after payment", due.remaining, property.currency)
      }
    }
    if !draft.planned && draft.kind.isDebtMovement,
      let loan = rows.entries.first(where: { $0.id == draft.relatedID && $0.kind == .loan }) {
      valueLine("Balance after payment", rows.observedLoanBalance(for: loan, through: draft.day, in: document), property.currency)
    }
    if draft.kind == .expense, let amount = draft.number("amount") {
      valueLine("Nonrecoverable portion", amount - (draft.number("eligible") ?? 0) -
        (draft.number("reserve") ?? 0), property.currency)
    }
  }

  @ViewBuilder private func detailFields(_ fields: [EstateField]) -> some View {
    if entry.kind != .acquisition { nameField }
    dateField
    statusField
    relationField
    if entry.kind == .lease {
      referencePicker("contactID", title: L10n.text("Tenant contact"), rows: property.entries.filter { $0.kind == .contact })
    }
    propertyPaymentReferences
    if entry.kind == .balance {
      Text(L10n.text("Enter the statement balance as of the end of this date. Later disbursements and principal repayments update it."))
        .font(.caption).foregroundStyle(.secondary)
    }
    ForEach(fields) { fieldView($0) }
    paymentLinkFields(showHint: true)
  }

  @ViewBuilder private var propertyPaymentReferences: some View {
    if entry.kind == .draw || entry.kind == .purchasePayment {
      referencePicker("milestoneID", title: L10n.text("Construction milestone"), rows: property.entries.filter { $0.kind == .milestone })
    }
    if entry.kind == .purchasePayment && entry.values["installmentFunding"] == "loan" {
      let draw = property.entries.first { $0.id.uuidString == entry.values["recordID"] }
      let loan = property.entries.first { $0.id == draw?.relatedID }
      LabeledContent(L10n.text("Allocated drawdown")) {
        VStack(alignment: .trailing, spacing: 3) {
          if let loan { Text(loan.name) }
          FinancialValue(estateMoney(entry.number("fundedAmount"), property.currency))
        }
      }
      Button(L10n.text("Remove drawdown allocation")) {
        entry.values["recordID"] = nil
        entry.values["fundedAmount"] = nil
        entry.values["installmentFunding"] = "unassigned"
      }.estateActionStyle()
    }
    if entry.kind == .draw {
      Text(L10n.text("Link a milestone to credit this drawdown against its planned funding."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private var nameField: some View {
    BookingField(L10n.text("Name")) { TextField(L10n.text("Name"), text: $entry.name) }
  }

  private var dateField: some View {
    let title = if cashContext != nil { L10n.text("Payment date") }
      else if journalMode != nil && entry.kind.alwaysPlanned && journalKindReady { L10n.text("First due date") }
      else if journalMode != nil && !journalKindReady { L10n.text("Date") }
      else if entry.kind == .balance { L10n.text("Statement date") }
      else if entry.kind == .loan { L10n.text("Loan start") }
      else if entry.kind == .refinance { L10n.text("New terms start") }
      else { entry.kind.dateTitle }
    return BookingField(title) {
      DatePicker(title, selection: Binding(
        get: { WorkbenchFormat.day(entry.day) ?? .now },
        set: { entry.day = WorkbenchFormat.iso($0) }
      ), displayedComponents: .date)
    }
  }

  @ViewBuilder private var statusField: some View {
    if !entry.kind.alwaysPlanned && !confirmingLoan {
      Group {
        if isLoanEntry {
          BookingField(L10n.text("Status")) {
            Picker(L10n.text("Status"), selection: $entry.planned) {
              Text(L10n.text("Confirmed")).tag(false)
              Text(L10n.text("Planned")).tag(true)
            }
          }
        } else {
          Toggle(L10n.text("Planned"), isOn: $entry.planned)
        }
      }.onChange(of: entry.planned) { _, planned in
        if !planned, let related = property.entries.first(where: { $0.id == entry.relatedID }),
          !entry.acceptsRelation(related) {
          entry.relatedID = nil
        }
      }
    }
  }

  @ViewBuilder private var relationField: some View {
    if confirmingLoan {
      LabeledContent(L10n.text("Loan"),
        value: property.entries.first(where: { $0.id == entry.relatedID })?.name ?? "—")
      Text(L10n.text("Saving confirms this loan together with its statement balance."))
        .font(.caption).foregroundStyle(.secondary)
    } else if let kind = entry.kind.relationKind {
      BookingField(kind.title) {
        Picker(kind.title, selection: $entry.relatedID) {
          Text(L10n.text("None")).tag(UUID?.none)
          ForEach(property.entries.filter { entry.acceptsRelation($0) }) {
            Text($0.name).tag(Optional($0.id))
          }
        }
      }
    }
  }

  @ViewBuilder private func paymentLinkFields(showHint: Bool) -> some View {
    if entry.kind.isCashFlow && !entry.planned {
      BookingField(L10n.text("Link existing payment")) {
        Picker(L10n.text("Link existing payment"), selection: $entry.transactionID) {
          Text(L10n.text("Track in property only")).tag(String?.none)
          ForEach(candidates) { transaction in
            Text(transactionLabel(transaction)).tag(Optional(transaction.id))
          }
          if let id = entry.transactionID, !candidates.contains(where: { $0.id == id }) {
            Text(L10n.text("Missing transaction")).tag(Optional(id))
          }
        }
      }
      if showHint {
        Text(L10n.text("Property records track cash flow. Use the account journal to create a bank transaction."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func referencePicker(_ key: String, title: String, rows: [RealEstateEntry]) -> some View {
    let current = entry.values[key] ?? ""
    return BookingField(title) {
      Picker(title, selection: value(key)) {
        Text(L10n.text("None")).tag("")
        if !current.isEmpty, !rows.contains(where: { $0.id.uuidString == current }) {
          Text(L10n.text("A related property record is missing.")).tag(current)
        }
        ForEach(rows) { Text($0.name).tag($0.id.uuidString) }
      }
    }
  }

  private func fieldView(_ field: EstateField) -> some View {
    let shownField = journalMode != nil && entry.kind == .draw && field.id == "amount"
      ? EstateField(field.id, "Drawdown amount", field.style, required: field.required) : field
    return EstateEntryField(field: shownField, entry: $entry, currency: property.currency,
      detailedEditor: detailedEditor || cashContext != nil || journalMode != nil)
  }

  private func value(_ key: String) -> Binding<String> {
    Binding(get: { entry.values[key] ?? "" }, set: { entry.values[key] = $0 })
  }

  private func transactionLabel(_ tx: PortfolioCore.Transaction) -> String {
    let account = document.accounts.first(where: { $0.id == tx.ownerId })?.name ?? tx.ownerId
    return account + " · " + WorkbenchFormat.money(tx.amount, tx.currency) + " · " + (tx.note ?? tx.type)
  }

  private func submit(andNew: Bool) async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    do {
      let entry = try RealEstateStore.normalize(entry, in: property, document: document)
      let saved: Bool
      if let saveBatch, !milestoneDrafts.isEmpty {
        let otherMilestones = try milestoneDrafts.map { try RealEstateStore.normalize($0, in: property, document: document) }
        saved = try await saveBatch([entry] + otherMilestones)
      } else {
        saved = try await save(entry, property, andNew)
      }
      if saved {
        if !andNew { dismiss() }
      }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

package struct EstateLoanEditorPreview: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let kind: RealEstateKind
  let day: String

  package init(property: RealEstateProperty, document: PortfolioDocument, kind: RealEstateKind, day: String) {
    self.property = property
    self.document = document
    self.kind = kind
    self.day = day
  }

  package var body: some View {
    let loan = property.entries.first { $0.kind == .loan }
    let choices = EstateEntryChoices(properties: document.realEstate ?? [property],
      preferredLoanID: loan?.id, kinds: RealEstateSection.financing.kinds, draft: makeDraft)
    let values: [String: String] = switch kind {
    case .payment: ["amount": "500", "interest": "231.13"]
    case .payoff: ["amount": "99500", "interest": "125", "fees": "55"]
    default: [:]
    }
    var entry = makeDraft(kind, property, kind == .loan ? nil : loan?.id, day)
    let _ = entry.values.merge(values) { _, new in new }
    EstateEntryEditor(entry: entry, property: property, document: document, isNew: true, choices: choices) { _, _, _ in true }
  }

  private func makeDraft(_ kind: RealEstateKind, _ property: RealEstateProperty, _ related: UUID?, _ day: String) -> RealEstateEntry {
    var entry = RealEstateEntry(kind: kind, name: kind.title, day: day, relatedID: related)
    if kind == .loan { entry.tracksLoanFromStart = property.isBeforeHandover(at: day) }
    return entry
  }
}

package struct EstateCashPaymentPreview: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let day: String

  package init(property: RealEstateProperty, document: PortfolioDocument, day: String) {
    self.property = property
    self.document = document
    self.day = day
  }

  package var body: some View {
    let entry = RealEstateEntry(kind: .expense, name: L10n.text("Property expense"),
      day: day, values: ["amount": "89"])
    let selection = EstateCashWindow(start: String(day.prefix(7)) + "-01", end: day, yearly: false)
    let choices = EstateEntryChoices(properties: document.realEstate ?? [property],
      preferredLoanID: nil, kinds: RealEstateKind.cashPaymentKinds, draft: { kind, _, related, date in
        RealEstateEntry(kind: kind, name: kind.title, day: date, relatedID: related)
      })
    EstateEntryEditor(entry: entry, property: property, document: document, isNew: true,
      choices: choices, cashContext: .init(window: selection, reportingDay: day, propertyID: nil)) { _, _, _ in true }
  }
}

package struct EstateJournalEditorPreview: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let assignment: Bool

  package init(property: RealEstateProperty, document: PortfolioDocument, assignment: Bool) {
    self.property = property
    self.document = document
    self.assignment = assignment
  }

  package var body: some View {
    let kind: RealEstateKind = assignment ? .draw : .constructionInterest
    if let entry = property.entries.first(where: { $0.kind == kind }) {
      let choices = assignment ? nil : EstateEntryChoices(properties: document.realEstate ?? [property],
        preferredLoanID: nil, kinds: RealEstateSection.journal.kinds, draft: { kind, _, related, day in
          RealEstateEntry(kind: kind, name: kind.title, day: day, relatedID: related)
        })
      EstateEntryEditor(entry: entry, property: property, document: document, isNew: !assignment,
        choices: choices, journalMode: .ready) { _, _, _ in true }
    }
  }
}
