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

struct EstateEntryEditor: View {
  @State var entry: RealEstateEntry
  let property: RealEstateProperty
  let document: PortfolioDocument
  var reportStamp: DocumentStamp? = nil
  var isNew = false
  var confirmingLoan = false
  var saveBatch: (([RealEstateEntry]) async throws -> Bool)? = nil
  let save: (RealEstateEntry, Bool) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false
  @State private var contributions: [RealEstateEntry] = []
  @State private var extraDate = Date.now
  @State private var extraAmount = ""
  @State private var milestoneDrafts: [RealEstateEntry] = []
  @State private var loaded = false

  private var journalDate: String { WorkbenchFormat.iso(.now) }

  private var planEditor: Bool {
    [.acquisition, .rentPlan, .capital, .tax, .scenario, .loan, .refinance, .milestone, .expense].contains(entry.kind)
  }

  private var normalized: RealEstateEntry? {
    try? RealEstateStore.normalize(entry, in: property, document: document)
  }

  private var actionTitle: String {
    switch entry.kind {
    case .acquisition: L10n.text("Save acquisition")
    case .rentPlan: L10n.text("Save rent plan")
    case .capital: L10n.text("Save equity")
    case .tax: L10n.text("Save tax assumptions")
    case .scenario: L10n.text("Save scenario")
    case .loan, .refinance: L10n.text("Save loan")
    case .milestone: L10n.text("Save payment schedule")
    default: L10n.text("Save")
    }
  }

  private var candidates: [PortfolioCore.Transaction] {
    let used = Set((document.realEstate ?? []).flatMap(\.entries)
      .filter { $0.id != entry.id }.compactMap(\.transactionID))
    let matching = document.transactions.filter { tx in
      tx.ownerType == "account" && tx.currency == property.currency && tx.date.prefix(10) == entry.day
        && !used.contains(tx.id)
    }
    if let selected = entry.transactionID,
      !matching.contains(where: { $0.id == selected }),
      let old = document.transactions.first(where: { $0.id == selected }) { return matching + [old] }
    return matching
  }

  var body: some View {
    let grouped = entry.kind.fields
    let accounting = grouped.filter { $0.style == .number || $0.style == .signed || $0.style == .direction }
    let details = grouped.filter { field in !accounting.contains { $0.id == field.id } }
    BookingEditorLayout(
      title: isNew ? entry.kind.addTitle : L10n.text("Edit %@", entry.kind.title),
      subtitle: property.name, symbol: entry.kind.isCashFlow ? "receipt" : "house",
      validation: saving ? L10n.text("Saving…") : planEditor && normalized == nil
        ? L10n.text("Complete the required fields.") : nil, error: error,
      actionTitle: actionTitle, cancel: { dismiss() },
      submit: { Task { await submit(andNew: false) } },
      submitAndNew: isNew && entry.kind.isCashFlow ? { Task { await submit(andNew: true) } } : nil,
      showsValidationSuccess: false, usesSolidPrimaryAction: planEditor, contentHeight: planEditor ? 625 : 535,
      width: planEditor ? 925 : accounting.isEmpty ? 615 : 840
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if planEditor {
          Text(L10n.text("Amounts in %@. Percentages and time periods are labeled at the relevant field.", property.currency))
            .font(.caption).foregroundStyle(.secondary)
        }
        if entry.kind == .acquisition {
          acquisitionEditor(grouped)
        } else if entry.kind == .loan || entry.kind == .refinance {
          loanEditor(grouped)
        } else if entry.kind == .rentPlan {
          rentEditor(grouped)
        } else if entry.kind == .capital {
          equityEditor(grouped)
        } else if entry.kind == .tax {
          taxEditor(grouped)
        } else if entry.kind == .scenario {
          scenarioEditor(grouped)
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
        BookingField(L10n.text("Note")) {
          TextField(L10n.text("Note"), text: value("note"), axis: .vertical)
        }
      }.disabled(saving)
    }
    .labeledContentStyle(EstateReportValueStyle())
    .onAppear {
      guard !loaded else { return }
      loaded = true
      if entry.kind == .milestone && !isNew {
        milestoneDrafts = property.entries.filter { $0.kind == .milestone && $0.planned && $0.id != entry.id }
          .sorted { $0.day < $1.day }
      }
      if planEditor {
        for field in entry.kind.fields where field.style == .number || field.style == .signed {
          if let amount = entry.number(field.id) { entry.values[field.id] = formattedInput(amount, field: field) }
        }
      }
    }
    .interactiveDismissDisabled(saving)
  }


  private func fields(_ all: [EstateField], _ ids: [String]) -> some View {
    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 10) {
      ForEach(ids.compactMap { id in all.first { $0.id == id } }) { fieldView($0) }
    }
  }

  private func replacing(_ draft: RealEstateEntry, additions: [RealEstateEntry] = []) -> RealEstateProperty {
    var copy = property
    copy.entries.removeAll { $0.id == draft.id }
    copy.entries += [draft] + additions
    if draft.kind == .acquisition { copy.constructionCompletionDay = draft.values["completion"] }
    return copy
  }

  @Environment(\.previewsReportLoading) private var previewsLoading

  private func projectionPreview<Content: View>(_ draft: RealEstateEntry, at day: String, horizon: Int,
    additions: [RealEstateEntry] = [], refinancing: Decimal? = nil, marketGrowth: Decimal? = nil,
    @ViewBuilder content: @escaping (RealEstateProjection?, Bool) -> Content
  ) -> some View {
    let stamp = reportStamp ?? DocumentStamp(identity: property.id, revision: 0)
    let key = EstateEditorPreviewRequest(report: .init(document: stamp, day: day, propertyID: property.id),
      horizon: horizon, entries: ([draft] + additions).map(EstateEditorPreviewRequest.Entry.init))
    let input = draft.kind == .scenario ? property : replacing(draft, additions: additions)
    return EstateCalculatedReport(key: key, document: stamp, interval: "Property editor forecast", calculate: { [document] in
      input.projection(in: document, at: day, horizon: horizon, refinancingRate: refinancing, marketGrowth: marketGrowth)
    }) { phase in
      if previewsLoading { content(nil, true) }
      else if let error = phase.error { EstateReportError(message: error) }
      else { content(phase.value, phase.isLoading) }
    }
  }

  private func loanEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 430, secondaryWidth: 315) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Loan agreement")) {
          detailFields([])
          fields(all, ["amount", "rate", "monthly", "initial", "repaymentStart", "interestOnly", "years"])
          if entry.kind == .loan {
            Toggle(L10n.text("Track from the first disbursement"), isOn: $entry.tracksLoanFromStart)
            Text(L10n.text(entry.tracksLoanFromStart
              ? "The opening balance is zero. Record each disbursement and principal repayment as it happens."
              : "For a loan already in progress, enter a dated opening balance if the early disbursements are missing."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        BookingCard(L10n.text("Fixed rate and refinancing")) {
          fields(all, ["fixedUntil", "fixedYears"])
          Text(L10n.text("Add a dated refinancing entry for the same loan to calculate its future balance."))
            .font(.caption).foregroundStyle(.secondary)
        }
        BookingCard(L10n.text("Disbursements and commitment interest")) {
          fields(all, ["commitmentFreeMonths", "commitmentRate"])
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Planning impact")) {
          if let draft = normalized {
            projectionPreview(draft, at: journalDate, horizon: 5) { plan, loading in
              let fullYear = plan?.years.first { $0.months.count == 12 && $0.months.allSatisfy { $0.rent > 0 } }
                ?? plan?.years.first { $0.id >= String(journalDate.prefix(4)) }
              valueLine("Loan commitments", plan?.commitments, property.currency, loading: loading)
              valueLine("Monthly payment", draft.number("monthly"), property.currency)
              if fullYear != nil || loading {
                estateValueLine("Year", fullYear?.id ?? "—", loading: loading)
                valueLine("Outstanding debt", fullYear?.debt, property.currency, loading: loading)
                valueLine("Interest", fullYear?.interest, property.currency, loading: loading)
              }
            }
          } else { validationPrompt }
        }
        if entry.kind == .loan {
          BookingCard(L10n.text("Outstanding debt")) {
            let current = normalized.flatMap { draft in
              replacing(draft).observedLoanBalance(for: draft, through: journalDate, in: document)
            }
            valueLine("Outstanding debt", current, property.currency)
            Text(L10n.text("Use a statement balance for an existing loan or to reconcile its recorded balance."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private func acquisitionEditor(_ all: [EstateField]) -> some View {
    let prices = ["unitPrice", "parkingPrice"]
    let fees = ["transferTax", "notary", "registry", "broker", "otherClosing"]
    return WorkbenchColumns(minimumPrimaryWidth: 435, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Purchase dates and status")) {
          detailFields([])
          fields(all, ["completion", "drawMethod"])
          if let handover = property.handoverDay {
            LabeledContent(L10n.text("Handover date"), value: WorkbenchFormat.dayLabel(handover))
          }
        }
        BookingCard(L10n.text("Purchase price")) {
          if !prices.contains(where: { entry.values[$0]?.isEmpty == false }) { fields(all, ["amount"]) }
          fields(all, prices)
        }
        BookingCard(L10n.text("Closing costs")) {
          if !fees.contains(where: { entry.values[$0]?.isEmpty == false }) { fields(all, ["fees"]) }
          fields(all, fees)
        }
        BookingCard(L10n.text("Documents")) { fields(all, ["file"]) }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Total investment")) {
          if let draft = normalized {
            projectionPreview(draft, at: journalDate, horizon: 1) { plan, loading in
              valueLine("Purchase price", draft.number("amount"), property.currency)
              valueLine("Closing costs", draft.number("fees"), property.currency)
              Divider()
              valueLine("Total investment", draft.number("amount").map { $0 + (draft.number("fees") ?? 0) }, property.currency)
              valueLine("Loan commitments", plan?.commitments, property.currency, loading: loading)
              valueLine("Initial equity", plan?.initialCapital, property.currency, loading: loading)
              valueLine("Funding buffer", plan?.purchaseFundingBuffer, property.currency, loading: loading)
            }
          } else { validationPrompt }
        }
        BookingCard(L10n.text("Asset allocation and assumptions")) {
          fields(all, ["buildingShare", "valueGrowth"])
          if let draft = normalized, let share = draft.number("buildingShare"),
            let home = draft.number("unitPrice") ?? draft.number("amount") {
            valueLine("Building value", home * share / 100, property.currency)
            valueLine("Land value", home * (100 - share) / 100, property.currency)
          }
        }
        BookingCard(L10n.text("Source")) { fields(all, ["source"]) }
      }
    }
  }

  private func rentEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Monthly rent")) {
          detailFields([])
          fields(all, ["amount", "parking", "utilities"])
        }
        BookingCard(L10n.text("Occupancy and growth")) { fields(all, ["vacancy", "growth"]) }
        BookingCard(L10n.text("Annual operating assumptions")) {
          fields(all, ["operatingAnnual", "recoverableAnnual", "reservesAnnual", "costGrowth"])
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Full-year impact")) {
          if let draft = normalized {
            let value = RealEstateRentAssumptions(draft)
            valueLine("Monthly rent", value.monthlyRent, property.currency)
            valueLine("Effective rent", value.annualEffectiveRent, property.currency)
            valueLine("Operating costs", -value.annualOwnerCosts, property.currency)
            valueLine("Reserve contributions", -value.annualReserves, property.currency)
            Divider()
            valueLine("Annual rent after costs and reserves", value.annualEffectiveRent - value.annualOwnerCosts - value.annualReserves,
              property.currency)
          } else { validationPrompt }
        }
        BookingCard(L10n.text("Effective date")) {
          Text(L10n.text("Confirmed leases take precedence from their effective date. Approved comparison plans remain available."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func equityEditor(_ all: [EstateField]) -> some View {
    let opening = property.entries.filter { $0.kind == .capital && $0.values["direction"] != "refund" }
      .min { $0.day < $1.day }
    let canBatch = saveBatch != nil && (opening == nil || opening?.id == entry.id)
    return WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text(canBatch ? "Initial equity" : "Capital contribution")) {
          detailFields([])
          fields(all, canBatch ? ["amount", "cashBuffer", "direction", "source"] : ["amount", "direction", "source"])
        }
        if canBatch {
          BookingCard(L10n.text("Plan an additional contribution")) {
            HStack(alignment: .top) {
              BookingField(L10n.text("Payment date")) {
                DatePicker(L10n.text("Payment date"), selection: $extraDate, displayedComponents: .date)
              }
              BookingField(L10n.text("Amount")) { TextField(property.currency, text: $extraAmount) }
            }
            Button(L10n.text("Add to payment schedule"), systemImage: "plus") { stageContribution() }
              .estateActionStyle().disabled(extraAmount.isEmpty)
            ForEach(contributions) { contribution in
              HStack {
                Text(WorkbenchFormat.dayLabel(contribution.day))
                Spacer()
                FinancialValue(estateMoney(contribution.number("amount"), property.currency))
                Button(L10n.text("Remove"), systemImage: "minus.circle") {
                  contributions.removeAll { $0.id == contribution.id }
                }.labelStyle(.iconOnly).estateActionStyle()
              }
            }
          }
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Acquisition funding")) {
          if let draft = normalized {
            projectionPreview(draft, at: journalDate, horizon: 1, additions: contributions) { plan, loading in
              valueLine("Total investment", plan?.investment, property.currency, loading: loading)
              valueLine("Loan commitments", plan?.commitments, property.currency, loading: loading)
              valueLine("Initial equity", plan?.initialCapital, property.currency, loading: loading)
              valueLine("Target cash buffer", plan?.cashBuffer, property.currency, loading: loading)
              Divider()
              valueLine("Funding buffer", plan?.purchaseFundingBuffer, property.currency, loading: loading)
            }
          } else { validationPrompt }
        }
        BookingCard(L10n.text("Equity in the payment schedule")) {
          Text(L10n.text("The plan adds scheduled contributions on their payment date and calculates any additional top-ups."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func stageContribution() {
    let candidate = RealEstateEntry(kind: .capital, name: L10n.text("Additional equity contribution"),
      day: WorkbenchFormat.iso(extraDate), planned: true, values: ["amount": extraAmount])
    do {
      let row = try RealEstateStore.normalize(candidate, in: property, document: document)
      contributions.append(row)
      extraAmount = ""
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func taxEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 440, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Tax estimate and payment year")) {
          BookingField(L10n.text("Effective date")) {
            DatePicker(L10n.text("Effective date"), selection: Binding(
              get: { WorkbenchFormat.day(entry.day) ?? .now },
              set: { entry.day = WorkbenchFormat.iso($0) }
            ), displayedComponents: .date)
          }
          fields(all, ["rate", "taxMonth", "depreciationStart", "depreciationMode"])
          Toggle(L10n.text("Tax assumptions reviewed"), isOn: Binding(
            get: { entry.values["taxReviewed"] == "yes" },
            set: { entry.values["taxReviewed"] = $0 ? "yes" : "no" }))
        }
        BookingCard(L10n.text("Building and parking")) {
          fields(all, ["depreciationBasis", "depreciationRate", "parkingBasis", "parkingAfARate"])
        }
        BookingCard(L10n.text("Optional special depreciation")) {
          fields(all, ["specialBasis", "specialRate", "specialYears", "source"])
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Cash-flow impact")) {
          if let draft = normalized, draft.values["taxReviewed"] == "yes" {
            projectionPreview(draft, at: max(draft.day, journalDate), horizon: 5) { plan, loading in
              if loading {
                EstatePendingValues(["Tax year", "Depreciation", "Taxable income", "Estimated tax effect", "Payment year", "After estimated taxes"])
              } else if let plan, let year = plan.years.first(where: { ($0.depreciation ?? 0) > 0 }),
                let payment = plan.years.first(where: { $0.id > year.id }) {
                LabeledContent(L10n.text("Tax year"), value: year.id)
                valueLine("Depreciation", year.depreciation, property.currency)
                valueLine("Taxable income", year.taxableIncome, property.currency)
                valueLine("Estimated tax effect", year.estimatedTaxForYear, property.currency)
                Divider()
                LabeledContent(L10n.text("Payment year"), value: payment.id)
                valueLine("After estimated taxes", payment.cashAfterTax, property.currency)
              }
            }
          } else {
            Text(L10n.text("Complete and review the assumptions to preview the tax cash flow."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if entry.values["taxBasisWarning"] != nil {
          BookingCard(L10n.text("Review special depreciation")) {
            Text(L10n.text("The workbook flags the special depreciation basis for review."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private func scenarioEditor(_ all: [EstateField]) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 430, secondaryWidth: 320) {
      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Holding period and sale")) {
          detailFields([])
          fields(all, ["holdingYears", "growth", "saleCostRate", "fees"])
        }
        BookingCard(L10n.text("Financing and returns")) {
          fields(all, ["refinanceRate", "financeRate", "reinvestRate", "source"])
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        BookingCard(L10n.text("Sale preview")) {
          if let draft = normalized {
            let first = Int(journalDate.prefix(4)) ?? 0
            let end = Int(draft.day.prefix(4)) ?? first
            projectionPreview(draft, at: journalDate, horizon: max(31, end - first + 2),
              refinancing: draft.number("refinanceRate"), marketGrowth: draft.number("growth")) { plan, loading in
              let result = plan?.estimateSale(draft)
              estateValueLine("Sale month", WorkbenchFormat.dayLabel(result?.saleMonth ?? draft.day), loading: loading)
              valueLine("Estimated sale value", result?.value, property.currency, loading: loading)
              valueLine("Outstanding debt", result?.debt, property.currency, loading: loading)
              valueLine("Sale costs", result?.fees, property.currency, loading: loading)
              Divider()
              valueLine("Net sale proceeds", result?.proceeds, property.currency, loading: loading)
              valueLine("Gain before taxes", result?.gain, property.currency, loading: loading)
            }
          } else { validationPrompt }
        }
        BookingCard(L10n.text("Net sale proceeds pending")) {
          Text(L10n.text("Enter sale costs and refinancing terms through the sale month."))
            .font(.caption).foregroundStyle(.secondary)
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
          fields(all, ["rate", "amount", "status", "source"])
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
        valueLine("Purchase price", price, property.currency)
        valueLine("Scheduled installments", total, property.currency)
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
          fields(all, ["category", "amount", "eligible", "reserve", "deductible"])
        }
        BookingCard(L10n.text("Supporting document")) { fields(all, ["file"]) }
      }

      BookingCard(L10n.text("Monthly reconciliation")) {
        LabeledContent(L10n.text("Month"), value: estateMonthLabel(entry.day))
        if let draft = normalized {
          valueLine("Amount", draft.number("amount"), property.currency)
          valueLine("Deductible amount", draft.number("deductible"), property.currency)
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
    if entry.kind != .acquisition {
      BookingField(L10n.text("Name")) { TextField(L10n.text("Name"), text: $entry.name) }
    }
    BookingField(entry.kind.dateTitle) {
      DatePicker(entry.kind.dateTitle, selection: Binding(
        get: { WorkbenchFormat.day(entry.day) ?? .now },
        set: { entry.day = WorkbenchFormat.iso($0) }
      ), displayedComponents: .date)
    }
    if !entry.kind.alwaysPlanned && !confirmingLoan {
      Toggle(L10n.text("Planned"), isOn: $entry.planned)
        .onChange(of: entry.planned) { _, planned in
          if !planned, let related = property.entries.first(where: { $0.id == entry.relatedID }),
            !entry.acceptsRelation(related) {
            entry.relatedID = nil
          }
        }
    }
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
    if entry.kind == .lease {
      referencePicker("contactID", title: L10n.text("Tenant contact"), rows: property.entries.filter { $0.kind == .contact })
    }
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
    if entry.kind == .balance {
      Text(L10n.text("Enter the statement balance as of the end of this date. Later disbursements and principal repayments update it."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if entry.kind == .maintenance {
      referencePicker("expenseID", title: L10n.text("Property expense"), rows: property.entries.filter { $0.kind == .expense })
    }
    if entry.kind == .document {
      referencePicker("recordID", title: L10n.text("Related record"), rows: property.entries.filter { $0.kind != .document })
    }
    ForEach(fields) { fieldView($0) }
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
      Text(L10n.text("Property records track cash flow. Use the account journal to create a bank transaction."))
        .font(.caption).foregroundStyle(.secondary)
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
    BookingField(L10n.text(field.label)) {
      switch field.style {
      case .direction:
        Picker(L10n.text(field.label), selection: Binding(
          get: { entry.values[field.id] ?? "receipt" }, set: { entry.values[field.id] = $0 }
        )) {
          Text(L10n.text("Receipt")).tag("receipt")
          Text(L10n.text("Refund or withdrawal")).tag("refund")
        }
      case .file:
        HStack {
          Text(entry.values[field.id].map { URL(fileURLWithPath: $0).lastPathComponent } ?? "—")
            .lineLimit(1).truncationMode(.middle)
          Spacer()
          Button(L10n.text("Choose File…")) {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            if panel.runModal() == .OK { entry.values[field.id] = panel.url?.path }
          }
        }
      default:
        if let choices = entry.kind.choices(for: field.id) {
          let current = entry.values[field.id] ?? ""
          Picker(L10n.text(field.label), selection: value(field.id)) {
            Text(L10n.text("None")).tag("")
            if !current.isEmpty && !choices.contains(where: { $0.0 == current }) { Text(current).tag(current) }
            ForEach(choices.indices, id: \.self) { index in Text(choices[index].1).tag(choices[index].0) }
          }
        } else {
          if planEditor && field.style == .date {
            optionalDate(field)
          } else if planEditor && (field.style == .number || field.style == .signed) {
            HStack(spacing: 5) {
              TextField(L10n.text(field.label), text: value(field.id)).monospacedDigit()
              if let unit = fieldUnit(field) { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
          } else {
            TextField(L10n.text(field.label), text: value(field.id)).monospacedDigit()
          }
        }
      }
    }
  }

  private func fieldUnit(_ field: EstateField) -> String? {
    if field.label.contains("(%)") || ["parkingAfARate", "specialRate", "depreciationRate"].contains(field.id) { return "%" }
    if field.id == "commitmentFreeMonths" { return L10n.text("Months") }
    if integerField(field) { return L10n.text("Years") }
    return property.currency
  }

  private func integerField(_ field: EstateField) -> Bool {
    ["fixedYears", "interestOnly", "years", "commitmentFreeMonths", "holdingYears", "specialYears", "taxMonth"].contains(field.id)
  }

  private func formattedInput(_ amount: Decimal, field: EstateField) -> String {
    if integerField(field) { return NSDecimalNumber(decimal: amount).stringValue }
    return amount.formatted(.number.grouping(.never).precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
  }

  private func optionalDate(_ field: EstateField) -> some View {
    HStack {
      if let date = WorkbenchFormat.day(entry.values[field.id]) {
        DatePicker(L10n.text(field.label), selection: Binding(get: { WorkbenchFormat.day(entry.values[field.id]) ?? date },
          set: { entry.values[field.id] = WorkbenchFormat.iso($0) }), displayedComponents: .date)
        Button(L10n.text("Clear date"), systemImage: "xmark.circle") { entry.values[field.id] = nil }
          .labelStyle(.iconOnly).estateActionStyle()
      } else {
        Button(L10n.text("Set date"), systemImage: "calendar") { entry.values[field.id] = entry.day }
          .estateActionStyle()
      }
    }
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
      if let saveBatch, !contributions.isEmpty || !milestoneDrafts.isEmpty {
        let otherMilestones = try milestoneDrafts.map { try RealEstateStore.normalize($0, in: property, document: document) }
        saved = try await saveBatch([entry] + contributions + otherMilestones)
      } else {
        saved = try await save(entry, andNew)
      }
      if saved {
        if !andNew { dismiss() }
      }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}


/// The screenshot host captures a single window, so place the same editor in that view tree.
package struct EstateEditorPreview: View {
  private let property: RealEstateProperty
  private let document: PortfolioDocument
  private let entry: RealEstateEntry

  package init(property: RealEstateProperty, document: PortfolioDocument, kind: RealEstateKind, day: String) {
    self.property = property
    self.document = document
    var entry = property.entries.first { $0.kind == kind }
      ?? RealEstateEntry(kind: kind, name: kind.title, day: day, planned: kind.alwaysPlanned)
    if kind == .acquisition { entry.values["completion"] = property.plannedConstructionEnd }
    self.entry = entry
  }

  package var body: some View {
    EstateEntryEditor(entry: entry, property: property, document: document, saveBatch: { _ in false },
      save: { _, _ in false })
  }
}
