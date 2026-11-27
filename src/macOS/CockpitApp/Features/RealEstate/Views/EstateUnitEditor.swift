import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct EstateUnitEditor: View {
  private let initialProperty: RealEstateProperty
  private let choices: [RealEstateProperty]
  private let document: PortfolioDocument
  private let reportingDay: String
  private let isNew: Bool
  private let remove: (() async throws -> Bool)?
  private let save: (RealEstateEntry, RealEstateProperty) async throws -> Bool
  @State private var entry: RealEstateEntry
  @State private var propertyID: UUID?
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden

  package init(property: RealEstateProperty, entry: RealEstateEntry, document: PortfolioDocument,
    reportingDay: String, isNew: Bool = false, choices: [RealEstateProperty] = [],
    remove: (() async throws -> Bool)? = nil,
    save: @escaping (RealEstateEntry, RealEstateProperty) async throws -> Bool
  ) {
    initialProperty = property
    self.choices = choices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    self.document = document
    self.reportingDay = reportingDay
    self.isNew = isNew
    self.remove = remove
    self.save = save
    var draft = entry
    if isNew { draft.name = "" }
    for field in entry.kind.fields where field.style == .number {
      if let amount = entry.number(field.id) {
        let input = field.formattedInput(amount)
        if let normalized = try? field.normalized(input), WorkbenchFormat.decimal(normalized) == amount {
          draft.values[field.id] = input
        }
      }
    }
    _entry = State(initialValue: draft)
  }

  private var isMaintenance: Bool { entry.kind == .maintenance }
  private var property: RealEstateProperty? {
    choices.isEmpty ? initialProperty : choices.first { $0.id == propertyID }
  }

  package var body: some View {
    BookingEditorLayout(title: isNew ? entry.kind.addTitle : L10n.text(isMaintenance ? "Edit maintenance task" : "Edit unit"),
      subtitle: choices.isEmpty ? initialProperty.name : nil, symbol: isMaintenance ? "wrench.and.screwdriver" : "house",
      validation: validation, error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() },
      submit: { Task { await submit() } }, submitAndNew: nil,
      showsValidationSuccess: false, usesSolidPrimaryAction: true, contentHeight: 480, width: 690,
      removal: removal
    ) {
      VStack(alignment: .leading, spacing: 14) {
        WorkbenchColumns(minimumPrimaryWidth: 285, secondaryWidth: 305, equalHeights: true) {
          BookingCard(L10n.text(isMaintenance ? "Maintenance task" : "Unit details"), fillsHeight: true) {
            details
          }
          BookingCard(L10n.text(isMaintenance ? "Schedule and budget" : "Availability and use"), fillsHeight: true) {
            if isMaintenance { maintenanceTerms }
            else { unitUse }
          }
        }
        BookingField(L10n.text("Note (optional)")) {
          TextField(L10n.text("Note"), text: value("note"), axis: .vertical).lineLimit(2...5)
        }
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .onChange(of: entry) { _, _ in error = nil }
    .onChange(of: propertyID) { _, _ in
      entry.relatedID = nil
      entry.values["expenseID"] = nil
      entry.planned = property?.status == .planning
      error = nil
    }
  }

  @ViewBuilder private var details: some View {
    if !choices.isEmpty {
      BookingField(L10n.text("Property")) {
        Picker(L10n.text("Property"), selection: $propertyID) {
          Text(L10n.text("Choose property")).tag(UUID?.none)
          ForEach(choices) { Text($0.name).tag(Optional($0.id)) }
        }
      }
    }
    BookingField(L10n.text("Record name")) {
      TextField(L10n.text("Record name"), text: $entry.name)
    }
    if isMaintenance {
      field("provider")
      if let property {
        let units = property.entries.filter { $0.kind == .unit && entry.acceptsRelation($0) }
        if !units.isEmpty || entry.relatedID != nil {
          BookingField(L10n.text("Unit")) {
            Picker(L10n.text("Unit"), selection: $entry.relatedID) {
              Text(L10n.text("None")).tag(UUID?.none)
              if let related = entry.relatedID, !units.contains(where: { $0.id == related }) {
                Text(L10n.text("A related property record is missing.")).tag(Optional(related))
              }
              ForEach(units) { Text($0.name).tag(Optional($0.id)) }
            }
          }
        }
      }
    } else {
      field("category")
      HStack(alignment: .top, spacing: 10) {
        field("area")
        field("rooms")
      }
    }
  }

  private var unitUse: some View {
    let use = property?.unitUse(entry, at: reportingDay) ?? "unknown"
    let title = use == "upcoming" ? L10n.text("Starts on %@", WorkbenchFormat.dayLabel(entry.day)) : estateRecordStatusTitle(use)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        BookingField(L10n.text("Status")) {
          Picker(L10n.text("Status"), selection: $entry.planned) {
            Text(L10n.text("In holdings")).tag(false)
            Text(L10n.text("Planned")).tag(true)
          }
        }
        dateField("Valid from")
      }
      Divider()
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Current use")).font(.subheadline.weight(.medium))
        StatusPill(active: use == "rented", title: title, tint: use == "vacant" ? WorkbenchStyle.gold : nil)
        if use == "rented" {
          Text(L10n.text("Based on the active lease for this unit.")).font(.caption).foregroundStyle(.secondary)
        } else if ["planned", "upcoming"].contains(use) {
          Text(L10n.text("Not yet in holdings")).font(.caption).foregroundStyle(.secondary)
        } else if use == "vacant", let property, property.confirmed(.vacancy, through: reportingDay).contains(where: {
          $0.relatedID == entry.id && ($0.values["until"].map { $0 >= reportingDay } ?? true)
        }) {
          Text(L10n.text("Based on a recorded vacancy.")).font(.caption).foregroundStyle(.secondary)
        }
      }
      if use != "rented" { field("use") }
    }
  }

  private var maintenanceTerms: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        dateField("Due date", key: entry.values["until"] == nil ? nil : "until")
        maintenanceStatus
      }
      field("amount", showsUnit: true)
      DisclosureGroup(L10n.text("Further details")) {
        VStack(alignment: .leading, spacing: 9) {
          if entry.values["until"] != nil {
            dateField("Date")
            Button(L10n.text("Clear end date")) { entry.values["until"] = nil }.estateActionStyle()
          } else {
            field("until", showsUnit: true)
          }
          Toggle(L10n.text("Planned"), isOn: $entry.planned)
          if let property {
            let expenses = property.entries.filter { $0.kind == .expense }
            if !expenses.isEmpty || entry.values["expenseID"] != nil {
              BookingField(L10n.text("Property expense")) {
                Picker(L10n.text("Property expense"), selection: value("expenseID")) {
                  Text(L10n.text("None")).tag("")
                  if let id = entry.values["expenseID"], !id.isEmpty,
                    !expenses.contains(where: { $0.id.uuidString == id }) {
                    Text(L10n.text("A related property record is missing.")).tag(id)
                  }
                  ForEach(expenses) { Text($0.name).tag($0.id.uuidString) }
                }
              }
            }
          }
        }.padding(.top, 7)
      }
    }
    .onChange(of: entry.planned) { _, _ in
      if let id = entry.relatedID, let related = property?.entries.first(where: { $0.id == id }),
        !entry.acceptsRelation(related) { entry.relatedID = nil }
    }
  }

  private var maintenanceStatus: some View {
    let title = L10n.text("Status")
    let choices = entry.kind.choices(for: "status") ?? []
    let status = entry.values["status"] ?? "scheduled"
    return BookingField(title) {
      Picker(title, selection: Binding(get: { status }, set: { entry.values["status"] = $0 })) {
        if !choices.contains(where: { $0.0 == status }) { Text(status).tag(status) }
        ForEach(choices, id: \.0) { choice in Text(choice.1).tag(choice.0) }
      }
    }
  }

  private func dateField(_ label: String, key: String? = nil) -> some View {
    let title = L10n.text(label)
    return BookingField(title) {
      DatePicker(title, selection: Binding(
        get: { WorkbenchFormat.day(key.flatMap { entry.values[$0] } ?? entry.day) ?? .now },
        set: { date in
          let day = WorkbenchFormat.iso(date)
          if let key { entry.values[key] = day }
          else { entry.day = day }
        }
      ), displayedComponents: .date)
    }
  }

  @ViewBuilder private func field(_ key: String, showsUnit: Bool = false) -> some View {
    if let field = entry.kind.fields.first(where: { $0.id == key }) {
      EstateEntryField(field: field, entry: $entry, currency: property?.currency ?? document.baseCurrency,
        detailedEditor: showsUnit, emptyChoiceTitle: L10n.text("Not specified"))
    }
  }

  private func value(_ key: String) -> Binding<String> {
    Binding(get: { entry.values[key] ?? "" }, set: { entry.values[key] = $0.isEmpty ? nil : $0 })
  }

  private var validation: String? {
    if saving { return L10n.text("Saving…") }
    guard let property else { return L10n.text("Choose property") }
    do {
      _ = try RealEstateStore.normalize(entry, in: property, document: document)
      return nil
    } catch { return error.localizedDescription }
  }

  private var removal: (confirmation: String, action: () -> Void)? {
    guard let remove else { return nil }
    return (L10n.text(isMaintenance ? "Remove this maintenance task?" : "Remove this unit?"), {
      Task { await commit(failure: L10n.text("Could not remove the property record."), remove) }
    })
  }

  private func submit() async {
    guard let property else { return }
    await commit(failure: L10n.text("Could not save the property.")) {
      try await save(RealEstateStore.normalize(entry, in: property, document: document), property)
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
