import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct EstateValuationEditor: View {
  private let property: RealEstateProperty
  private let document: PortfolioDocument
  private let isNew: Bool
  private let remove: (() async throws -> Bool)?
  private let save: (RealEstateEntry) async throws -> Bool
  @State private var entry: RealEstateEntry
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden

  package init(property: RealEstateProperty, entry: RealEstateEntry, document: PortfolioDocument,
    isNew: Bool = false, remove: (() async throws -> Bool)? = nil,
    save: @escaping (RealEstateEntry) async throws -> Bool
  ) {
    self.property = property
    self.document = document
    self.isNew = isNew
    self.remove = remove
    self.save = save
    var draft = entry
    if let amount = entry.number("amount") {
      let input = amount.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
      if let normalized = try? WorkbenchFormat.localizedDecimal(input, label: L10n.text("Full market value")),
        WorkbenchFormat.decimal(normalized) == amount {
        draft.values["amount"] = input
      }
    }
    _entry = State(initialValue: draft)
  }

  package var body: some View {
    BookingEditorLayout(title: isNew ? RealEstateKind.valuation.addTitle : RealEstateKind.valuation.title,
      subtitle: property.name, symbol: "house", validation: validation, error: error,
      actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: { Task { await submit() } },
      submitAndNew: nil, showsValidationSuccess: false, usesSolidPrimaryAction: true,
      contentHeight: 430, width: 690, removal: removal
    ) {
      VStack(alignment: .leading, spacing: 14) {
        WorkbenchColumns(minimumPrimaryWidth: 285, secondaryWidth: 285, equalHeights: true) {
          BookingCard(L10n.text("Valuation details"), fillsHeight: true) {
            details
          }
          BookingCard(L10n.text("Property market value"), fillsHeight: true,
            background: WorkbenchStyle.teal.opacity(0.09)
          ) {
            marketValue
          }
        }
        BookingField(L10n.text("Note (optional)")) {
          TextField(L10n.text("Note"), text: value("note"), axis: .vertical)
            .lineLimit(2...5)
        }
      }.labeledContentStyle(EstateReportValueStyle())
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .onChange(of: entry) { _, _ in error = nil }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        BookingField(L10n.text("Assessed on")) {
          DatePicker(L10n.text("Assessed on"), selection: Binding(
            get: { WorkbenchFormat.day(entry.day) ?? .now },
            set: { entry.day = WorkbenchFormat.iso($0) }
          ), displayedComponents: .date)
        }
        BookingField(L10n.text("Status")) {
          Picker(L10n.text("Status"), selection: $entry.planned) {
            Text(L10n.text("Confirmed")).tag(false)
            Text(L10n.text("Planned")).tag(true)
          }
        }
      }
      BookingField(L10n.text("Valuation name")) {
        TextField(L10n.text("Valuation name"), text: $entry.name)
      }
      BookingField(L10n.text("Source (optional)")) {
        TextField(L10n.text("Source"), text: value("source"), prompt: Text(L10n.text("e.g. appraisal")))
      }
    }
  }

  private var marketValue: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        TextField(L10n.text("Full market value"), text: value("amount"))
          .font(.system(size: 27, weight: .semibold)).monospacedDigit().textFieldStyle(.plain)
          .accessibilityHint(property.currency)
        Text(property.currency == "EUR" ? "€" : property.currency)
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
      .padding(10)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 6))
      .overlay {
        RoundedRectangle(cornerRadius: 6).strokeBorder(WorkbenchStyle.panelBorder).allowsHitTesting(false)
      }
      Divider()
      VStack(alignment: .leading, spacing: 4) {
        LabeledContent(L10n.text("Ownership share")) {
          FinancialValue(WorkbenchFormat.number(property.sharePercent) + " %").monospacedDigit()
        }
        Text(L10n.text("From property details")).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var validation: String? {
    if saving { return L10n.text("Saving…") }
    do {
      _ = try RealEstateStore.normalize(entry, in: property, document: document)
      return nil
    } catch { return error.localizedDescription }
  }

  private var removal: (confirmation: String, action: () -> Void)? {
    guard let remove else { return nil }
    return (L10n.text("Remove this valuation?"), {
      Task { await commit(failure: L10n.text("Could not remove the valuation."), remove) }
    })
  }

  private func value(_ key: String) -> Binding<String> {
    Binding(get: { entry.values[key] ?? "" }, set: { entry.values[key] = $0 })
  }

  private func submit() async {
    await commit(failure: L10n.text("Could not save the valuation.")) {
      try await save(RealEstateStore.normalize(entry, in: property, document: document))
    }
  }

  private func commit(failure: String, _ operation: () async throws -> Bool) async {
    guard !saving, !hidden else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      if try await operation() { dismiss() }
      else { error = failure }
    } catch { self.error = error.localizedDescription }
  }
}
