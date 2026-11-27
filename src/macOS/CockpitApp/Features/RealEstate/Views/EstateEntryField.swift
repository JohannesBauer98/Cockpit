import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateEntryField: View {
  let field: EstateField
  @Binding var entry: RealEstateEntry
  let currency: String
  var detailedEditor = true
  var emptyChoiceTitle = L10n.text("None")

  var body: some View {
    BookingField(L10n.text(field.label)) {
      switch field.style {
      case .direction:
        Picker(L10n.text(field.label), selection: Binding(
          get: { entry.values[field.id] ?? "receipt" }, set: { entry.values[field.id] = $0 }
        )) {
          Text(L10n.text("Receipt")).tag("receipt")
          Text(L10n.text("Refund or withdrawal")).tag("refund")
        }
      default:
        if let choices = entry.kind.choices(for: field.id) {
          let current = entry.values[field.id] ?? ""
          Picker(L10n.text(field.label), selection: value(field.id)) {
            Text(emptyChoiceTitle).tag("")
            if !current.isEmpty && !choices.contains(where: { $0.0 == current }) { Text(current).tag(current) }
            ForEach(choices.indices, id: \.self) { index in Text(choices[index].1).tag(choices[index].0) }
          }
        } else {
          if detailedEditor && field.style == .date {
            optionalDate(field)
          } else if detailedEditor && (field.style == .number || field.style == .signed) {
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
    if field.label.contains("(%)") { return "%" }
    if field.id == "commitmentFreeMonths" { return L10n.text("Months") }
    if field.id == "taxYear" { return nil }
    if field.isInteger { return L10n.text("Years") }
    return currency
  }

  private func optionalDate(_ field: EstateField) -> some View {
    HStack {
      if let date = WorkbenchFormat.day(entry.values[field.id]) {
        DatePicker(L10n.text(field.label), selection: Binding(get: { WorkbenchFormat.day(entry.values[field.id]) ?? date },
          set: { setValue(WorkbenchFormat.iso($0), for: field.id) }), displayedComponents: .date)
        Button(L10n.text("Clear date"), systemImage: "xmark.circle") { setValue(nil, for: field.id) }
          .labelStyle(.iconOnly).estateActionStyle()
      } else {
        Button(L10n.text("Set date"), systemImage: "calendar") { setValue(entry.day, for: field.id) }
          .estateActionStyle()
      }
    }
  }

  private func value(_ key: String) -> Binding<String> {
    Binding(get: { entry.values[key] ?? "" }, set: { setValue($0, for: key) })
  }

  private func setValue(_ value: String?, for key: String) {
    guard entry.values[key] != value else { return }
    entry.values[key] = value
  }
}
