import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PortfolioGroupEditor: View {
  let original: PortfolioGroup?
  @ObservedObject var model: AppModel
  let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var accounts: Set<String>
  @State private var portfolios: Set<String>
  @State private var weights: GroupWeightDraft
  @State private var error: String?
  @State private var deleting = false

  init(original: PortfolioGroup?, model: AppModel, onSave: @escaping (String) -> Void) {
    self.original = original
    self.model = model
    self.onSave = onSave
    _name = State(initialValue: original?.name ?? "")
    _accounts = State(initialValue: Set(original?.accountIds ?? []))
    _portfolios = State(initialValue: Set(original?.portfolioIds ?? []))
    _weights = State(initialValue: GroupWeightDraft(original))
  }

  var body: some View {
    SheetLayout(
      title: original == nil ? "Kontengruppe anlegen" : "Kontengruppe bearbeiten",
      subtitle: "Wähle Konten, Depots und ihre Anteile für die gemeinsame Auswertung.",
      error: error, actionTitle: "Speichern", cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Text("Der Anteil gilt je Konto oder Depot. Möglich sind 0,01 bis 100 Prozent.")
        .font(.caption).foregroundStyle(.secondary)
      if !model.document.accounts.isEmpty {
        Section("Konten") {
          ForEach(model.document.accounts) { account in
            memberRow(
              account.id, name: "\(account.name) · \(account.currency)", selection: $accounts)
          }
        }
      }
      if !model.document.portfolios.isEmpty {
        Section("Depots") {
          ForEach(model.document.portfolios) { portfolio in
            memberRow(portfolio.id, name: portfolio.name, selection: $portfolios)
          }
        }
      }
      if original != nil {
        Button("Gruppe löschen …", role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog("Kontengruppe löschen?", isPresented: $deleting, titleVisibility: .visible)
    {
      Button("Gruppe löschen", role: .destructive, action: delete)
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Die Konten, Depots und ihre Buchungen bleiben im Portfolio.")
    }
  }

  private func member(_ id: String, selection: Binding<Set<String>>) -> Binding<Bool> {
    Binding(
      get: { selection.wrappedValue.contains(id) },
      set: { included in
        if included { selection.wrappedValue.insert(id) } else { selection.wrappedValue.remove(id) }
      })
  }

  private func memberRow(_ id: String, name: String, selection: Binding<Set<String>>) -> some View {
    HStack {
      Toggle(name, isOn: member(id, selection: selection))
      Spacer(minLength: 8)
      if selection.wrappedValue.contains(id) {
        TextField(
          "Anteil für \(name) in Prozent",
          text: Binding(get: { weights[id] }, set: { weights[id] = $0 }),
          prompt: Text("100")
        )
        .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 65)
        Text("%").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
      }
    }
  }

  private func save() {
    let id = original?.id ?? UUID().uuidString.lowercased()
    if model.updateDocument(
      "Kontengruppe gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        guard !accounts.isEmpty || !portfolios.isEmpty else {
          throw ViewInputError("Wähle mindestens ein Konto oder Depot aus.")
        }
        let currentAccounts = document.accounts.filter { accounts.contains($0.id) }.map(\.id)
        let currentPortfolios = document.portfolios.filter { portfolios.contains($0.id) }.map(\.id)
        guard currentAccounts.count == accounts.count, currentPortfolios.count == portfolios.count
        else {
          throw ViewInputError("Mindestens ein ausgewähltes Konto oder Depot fehlt inzwischen.")
        }
        var groups = document.portfolioGroups ?? []
        if let original, !groups.contains(original) {
          throw ViewInputError("Diese Kontengruppe wurde inzwischen geändert.")
        }
        var row = original ?? PortfolioGroup(id: id, name: name, portfolioIds: [], accountIds: [])
        row.name = name
        if Set(row.portfolioIds) != portfolios { row.portfolioIds = currentPortfolios }
        if Set(row.accountIds) != accounts { row.accountIds = currentAccounts }
        row.weights = try weights.weights(
          for: row.accountIds + row.portfolioIds, names: ledgerNames(document))
        upsert(row, in: &groups)
        document.portfolioGroups = groups
      })
    {
      onSave(id)
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func delete() {
    guard let original else { return }
    if model.updateDocument(
      "Kontengruppe gelöscht",
      { document in
        guard var groups = document.portfolioGroups,
          let index = groups.firstIndex(of: original)
        else {
          throw ViewInputError("Diese Kontengruppe wurde inzwischen geändert.")
        }
        try validatePortfolioGroupRemoval(original.id, from: document)
        groups.remove(at: index)
        document.portfolioGroups = groups
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
