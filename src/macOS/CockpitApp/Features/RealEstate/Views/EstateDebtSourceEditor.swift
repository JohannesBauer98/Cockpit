import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateDebtSourceEditor: View {
  let entry: RealEstateEntry
  let choice: EstateWorkbookDebtChoice
  let property: RealEstateProperty
  let save: (RealEstateEntry) async throws -> Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var source: EstateWorkbookDebtSource
  @State private var manual: String
  @State private var saving = false
  @State private var error: String?

  init(entry: RealEstateEntry, choice: EstateWorkbookDebtChoice, property: RealEstateProperty,
    save: @escaping (RealEstateEntry) async throws -> Bool
  ) {
    self.entry = entry
    self.choice = choice
    self.property = property
    self.save = save
    let initial = choice.source(for: entry)
    _source = State(initialValue: choice.supports(initial, manual: entry.number("balance")) ? initial : .unresolved)
    _manual = State(initialValue: initial == .manual ? (entry.values["balance"] ?? "") : "")
  }

  var body: some View {
    BookingEditorLayout(title: L10n.text("Balance source for %@", choice.year),
      subtitle: property.name, symbol: "building.columns", validation: validation, error: error,
      actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: { Task { await submit() } },
      submitAndNew: nil, showsValidationSuccess: false, contentHeight: 460, width: 640
    ) {
      BookingCard(L10n.text("Expected loan balance")) {
        valueLine("Current draft", entry.number("balance"), property.currency)
        valueLine("Finanzierungsplan", choice.financing, property.currency)
        valueLine("Jahres-Cashflow", choice.cashFlow, property.currency)
        if let year = choice.lookupYear, year != choice.year {
          Text(L10n.text("Cash-flow formula refers to financing year %@.", year))
            .font(.caption).foregroundStyle(.secondary)
        }
        Picker(L10n.text("Balance source"), selection: $source) {
          ForEach(EstateWorkbookDebtSource.workbookChoices, id: \.self) { item in
            if choice.supports(item) { Text(item.title).tag(item) }
          }
          Text(EstateWorkbookDebtSource.manual.title).tag(EstateWorkbookDebtSource.manual)
        }
        if source == .manual {
          BookingField(L10n.text("Expected loan balance")) {
            TextField(L10n.text("Expected loan balance"), text: $manual)
          }
        }
        Text(L10n.text("This choice sets the forecast balance. Cash-flow amounts retain their own source."))
          .font(.caption).foregroundStyle(.secondary)
      }.disabled(saving)
    }
    .interactiveDismissDisabled(saving)
  }

  private var manualAmount: Decimal? {
    let label = L10n.text("Expected loan balance")
    return WorkbenchFormat.decimal(try? WorkbenchFormat.localizedDecimal(manual, label: label))
  }

  private var validation: String? {
    if saving { return L10n.text("Saving…") }
    if source == .manual && manualAmount == nil { return L10n.text("Enter a valid planned balance.") }
    return nil
  }

  private func submit() async {
    guard !hidden, validation == nil else { return }
    saving = true
    defer { saving = false }
    do {
      if try await save(choice.applying(source, to: entry, manual: manualAmount)) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}
