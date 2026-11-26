import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateMoveOutEditor: View {
  let property: RealEstateProperty
  let lease: RealEstateEntry
  let save: (Date, Bool) async throws -> Bool
  @State private var end: Date
  @State private var vacancy = false
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(property: RealEstateProperty, lease: RealEstateEntry, date: Date,
    save: @escaping (Date, Bool) async throws -> Bool
  ) {
    self.property = property
    self.lease = lease
    self.save = save
    _end = State(initialValue: max(WorkbenchFormat.day(lease.day) ?? date,
      WorkbenchFormat.day(lease.values["until"]) ?? date))
  }

  var body: some View {
    SheetLayout(title: L10n.text("Record move-out"), subtitle: property.name + " · " + lease.name,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() },
      submit: { Task { await submit() } }, submitting: saving) {
        Section(L10n.text("Lease")) {
          DatePicker(L10n.text("End date"), selection: $end,
            in: (WorkbenchFormat.day(lease.day) ?? .distantPast)..., displayedComponents: .date)
          if lease.relatedID != nil {
            Toggle(L10n.text("Record vacancy from the following day"), isOn: $vacancy)
          }
        }
      }
      .interactiveDismissDisabled(saving)
  }

  private func submit() async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    do {
      if try await save(end, vacancy) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}
