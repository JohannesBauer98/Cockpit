import AppContracts
import AppKit
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateEntryField: View {
  let field: EstateField
  @Binding var entry: RealEstateEntry
  let currency: String
  var planEditor = true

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
    if field.id == "depreciationArea" { return "m²" }
    if field.label.contains("(%)") || ["parkingAfARate", "specialRate", "depreciationRate"].contains(field.id) { return "%" }
    if field.id == "taxMonth" { return nil }
    if field.id == "commitmentFreeMonths" { return L10n.text("Months") }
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
    if entry.kind == .tax, key != "source", key != "taxReviewed" {
      entry.values["taxReviewed"] = "no"
      if key == "depreciationMode", entry.workbookDepreciation != nil {
        for term in ["specialBasis", "specialRate", "specialYears"] { entry.values[term] = nil }
      }
    }
    entry.values[key] = value
  }
}
