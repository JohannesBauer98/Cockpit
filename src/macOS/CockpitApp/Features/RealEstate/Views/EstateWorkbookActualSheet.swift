import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateWorkbookActualSheet: View {
  let property: RealEstateProperty
  let day: String
  let save: (RealEstateEntry) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var sheet = ""
  @State private var cell = ""
  @State private var bookingDay = ""
  @State private var name = ""
  @State private var amount = ""
  @State private var kind = RealEstateKind.expense
  @State private var lease: UUID?
  @State private var confirmed = false
  @State private var saving = false
  @State private var error: String?

  private var today: String { WorkbenchFormat.iso(.now) }
  private var actualSheets: [RealEstateSourceSheet] { property.sourceSheets?.filter { $0.id.hasSuffix("-Ist") } ?? [] }
  private var cached: Decimal? {
    EstateWorkbookActual.value(property: property, sheet: sheet, cell: cell.trimmingCharacters(in: .whitespaces).uppercased())
  }

  var body: some View {
    BookingEditorLayout(title: L10n.text("Record a payment from Excel"), subtitle: property.name,
      symbol: "tablecells", validation: saving ? L10n.text("Saving…") : confirmationStatus,
      error: error, actionTitle: L10n.text("Record payment"), cancel: { dismiss() },
      submit: { Task { await submit() } }, submitAndNew: nil, showsValidationSuccess: false,
      contentHeight: 530, width: 810) {
        VStack(alignment: .leading, spacing: 14) {
          WorkbenchColumns(minimumPrimaryWidth: 320, secondaryWidth: 320) {
            sourceCard
            paymentCard
          }
          Toggle(L10n.text("I checked this individual payment and its date against my records."), isOn: $confirmed)
            .disabled(cached == nil)
        }.disabled(saving)
    }
    .onAppear { if bookingDay.isEmpty { bookingDay = min(day, today) } }
    .onChange(of: sheet) { _, _ in confirmed = false }
    .onChange(of: cell) { _, _ in confirmed = false }
    .onChange(of: bookingDay) { _, _ in confirmed = false }
    .onChange(of: amount) { _, _ in confirmed = false }
    .onChange(of: kind) { _, _ in confirmed = false }
    .interactiveDismissDisabled(saving)
  }

  private var confirmationStatus: String? {
    if cached == nil { return L10n.text("Choose an actuals sheet and enter a numeric cell.") }
    if !confirmed { return L10n.text("Confirm the individual payment before recording it.") }
    return nil
  }

  private var sourceCard: some View {
    BookingCard(L10n.text("Workbook source")) {
      Picker(L10n.text("Worksheet"), selection: $sheet) {
        Text(L10n.text("Choose worksheet")).tag("")
        ForEach(actualSheets) { Text($0.id).tag($0.id) }
      }
      BookingField(L10n.text("Cell address")) {
        TextField(L10n.text("Cell address"), text: $cell, prompt: Text("C7"))
          .accessibilityLabel(L10n.text("Cell address"))
      }
      valueLine("Workbook amount", cached, property.currency)
      Text(L10n.text("Workbook summaries may include formulas and estimates. Use the cell as a reference for one verified payment."))
        .font(.caption).foregroundStyle(.secondary)
      if let selected = actualSheets.first(where: { $0.id == sheet }) {
        DisclosureGroup(L10n.text("Excel source cells")) {
          EstateWorkbookSource(sheets: [selected], source: property.sourceName ?? "", showsDebtNote: false)
            .id(selected.id)
        }
      }
    }
  }

  private var paymentCard: some View {
    BookingCard(L10n.text("Booking details")) {
      Picker(L10n.text("Transaction type"), selection: $kind) {
        ForEach([RealEstateKind.rent, .expense, .refund, .constructionInterest], id: \.self) {
          Text($0.title).tag($0)
        }
      }
      BookingField(L10n.text("Date")) {
        TextField(L10n.text("Date"), text: $bookingDay, prompt: Text("YYYY-MM-DD"))
          .accessibilityLabel(L10n.text("Date"))
      }
      BookingField(L10n.text("Amount")) { TextField(L10n.text("Amount"), text: $amount) }
      BookingField(L10n.text("Name")) { TextField(L10n.text("Name"), text: $name) }
      if kind == .rent {
        Picker(L10n.text("Lease"), selection: $lease) {
          Text(L10n.text("None")).tag(UUID?.none)
          ForEach(property.entries.filter { $0.kind == .lease && !$0.planned && $0.day <= bookingDay &&
            ($0.values["until"].map { $0 >= bookingDay } ?? true) }) {
            Text($0.name).tag(Optional($0.id))
          }
        }
      }
    }
  }

  private func submit() async {
    guard !hidden, !saving, confirmed else { return }
    saving = true
    defer { saving = false }
    do {
      let entry = try EstateWorkbookActual.entry(property: property, sheet: sheet, cell: cell, day: bookingDay,
        through: today, kind: kind, amount: amount, name: name, lease: kind == .rent ? lease : nil)
      if try await save(entry) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}
