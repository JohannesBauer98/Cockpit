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
  let save: (RealEstateProperty) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false

  var body: some View {
    SheetLayout(
      title: new ? L10n.text("Add property") : L10n.text("Edit property"),
      subtitle: nil, error: error, actionTitle: L10n.text("Save"),
      cancel: { dismiss() }, submit: { Task { await submit() } }, submitting: saving
    ) {
      Section(L10n.text("Property details")) {
        TextField(L10n.text("Name"), text: $property.name)
        TextField(L10n.text("Address"), text: $property.address)
        TextField(L10n.text("Type"), text: $property.category)
        TextField(L10n.text("Currency"), text: $property.currency).disabled(hasHistory)
        TextField(L10n.text("Ownership (%)"), text: $property.sharePercent)
      }
      Section(L10n.text("Holding status")) {
        Picker(L10n.text("Status"), selection: $property.status) {
          ForEach(RealEstateStatus.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Toggle(L10n.text("Debt-free confirmed"), isOn: $property.debtFree)
        TextField(L10n.text("Note"), text: $property.note, axis: .vertical)
      }
    }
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
      guard draft.fraction > 0 && draft.fraction <= 1 else {
        throw EstateInputError(L10n.text("Ownership must be greater than zero and at most 100%."))
      }
      guard draft.status != .sold || draft.entries.contains(where: { $0.kind == .sale && !$0.planned })
      else { throw EstateInputError(L10n.text("Record a sale before marking the property as sold.")) }
      if try await save(draft) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

struct EstateEntryEditor: View {
  @State var entry: RealEstateEntry
  let property: RealEstateProperty
  let document: PortfolioDocument
  let save: (RealEstateEntry) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false

  private var candidates: [PortfolioCore.Transaction] {
    let matching = document.transactions.filter { tx in
      guard tx.ownerType == "account", tx.currency == property.currency,
        tx.date.prefix(10) == entry.day else { return false }
      return !((document.realEstate ?? []).flatMap(\.entries).contains {
        $0.transactionID == tx.id && $0.id != entry.id
      })
    }
    if let selected = entry.transactionID,
      !matching.contains(where: { $0.id == selected }),
      let old = document.transactions.first(where: { $0.id == selected }) { return matching + [old] }
    return matching
  }

  var body: some View {
    SheetLayout(
      title: entry.kind.title, subtitle: property.name, error: error,
      actionTitle: L10n.text("Save"), cancel: { dismiss() },
      submit: { Task { await submit() } }, submitting: saving
    ) {
      Section(L10n.text("Details")) {
        TextField(L10n.text("Name"), text: $entry.name)
        DatePicker(L10n.text("Date"), selection: Binding(
          get: { WorkbenchFormat.day(entry.day) ?? .now },
          set: { entry.day = WorkbenchFormat.iso($0) }
        ), displayedComponents: .date)
        Toggle(L10n.text("Planned"), isOn: $entry.planned)
          .disabled([.rentPlan, .annualPlan, .scenario, .recurring].contains(entry.kind))
        if let kind = entry.kind.relationKind {
          Picker(kind.title, selection: $entry.relatedID) {
            Text(L10n.text("None")).tag(UUID?.none)
            ForEach(property.entries.filter { $0.kind == kind && (entry.planned || !$0.planned) }) {
              Text($0.name).tag(Optional($0.id))
            }
          }
        }
      }
      Section(L10n.text("Amounts and terms")) {
        ForEach(entry.kind.fields) { field in
          fieldView(field)
        }
        TextField(L10n.text("Note"), text: value("note"), axis: .vertical)
      }
      if entry.kind.isCashFlow && !entry.planned {
        Section(L10n.text("Account transaction")) {
          Picker(L10n.text("Link existing payment"), selection: $entry.transactionID) {
            Text(L10n.text("Track in property only")).tag(String?.none)
            ForEach(candidates) { transaction in
              Text(transactionLabel(transaction)).tag(Optional(transaction.id))
            }
            if let id = entry.transactionID, !candidates.contains(where: { $0.id == id }) {
              Text(L10n.text("Missing transaction")).tag(Optional(id))
            }
          }
          Text(L10n.text("Property records track cash flow. Use the account journal to create a bank transaction."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  @ViewBuilder private func fieldView(_ field: EstateField) -> some View {
    switch field.style {
    case .direction:
      Picker(L10n.text(field.label), selection: Binding(
        get: { entry.values[field.id] ?? "receipt" },
        set: { entry.values[field.id] = $0 }
      )) {
        Text(L10n.text("Receipt")).tag("receipt")
        Text(L10n.text("Refund or withdrawal")).tag("refund")
      }
    case .file:
      LabeledContent(L10n.text(field.label)) {
        HStack {
          Text(entry.values[field.id].map { URL(fileURLWithPath: $0).lastPathComponent } ?? "—")
            .lineLimit(1)
          Button(L10n.text("Choose File…")) {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            if panel.runModal() == .OK { entry.values[field.id] = panel.url?.path }
          }
        }
      }
    default:
      TextField(L10n.text(field.label), text: value(field.id))
        .monospacedDigit()
    }
  }

  private func value(_ key: String) -> Binding<String> {
    Binding(get: { entry.values[key] ?? "" }, set: { entry.values[key] = $0 })
  }

  private func transactionLabel(_ tx: PortfolioCore.Transaction) -> String {
    let account = document.accounts.first(where: { $0.id == tx.ownerId })?.name ?? tx.ownerId
    return account + " · " + WorkbenchFormat.money(tx.amount, tx.currency) + " · " + (tx.note ?? tx.type)
  }

  private func submit() async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    do {
      let entry = try RealEstateStore.normalize(entry, in: property, document: document)
      if try await save(entry) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

