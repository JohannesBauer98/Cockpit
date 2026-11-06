import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PortfolioGroupEditor: View {
  let original: PortfolioGroup?
  @ObservedObject var model: AppModel
  let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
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
      title: original == nil
        ? L10n.text("Kontengruppe anlegen") : L10n.text("Kontengruppe bearbeiten"),
      subtitle: L10n.text("Wähle Konten, Depots und ihre Anteile für die gemeinsame Auswertung."),
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Text(L10n.text("Der Anteil gilt je Konto oder Depot. Möglich sind 0,01 bis 100 Prozent."))
        .font(.caption).foregroundStyle(.secondary)
      let sharedIDs = Set(model.document.accounts.map(\.id)).intersection(model.document.portfolios.map(\.id))
      if !sharedIDs.isDisjoint(with: accounts.union(portfolios)) {
        Text(
          L10n.text(
            "Ein ausgewähltes Konto oder Depot teilt seine ID. Diese Gruppe bleibt in Vermögen und in SQLite-Sicherungen erhalten. Der PP-XML-Export ist gesperrt."
          )
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      if !model.document.accounts.isEmpty {
        Section(L10n.text("Konten")) {
          ForEach(model.document.accounts) { account in
            memberRow(
              .account(account.id), name: "\(account.name) · \(account.currency)", selection: $accounts)
          }
        }
      }
      if !model.document.portfolios.isEmpty {
        Section(L10n.text("Depots")) {
          ForEach(visibility.portfolios(in: model.document)) { portfolio in
            memberRow(
              .portfolio(portfolio.id), name: assetStatusLabel(portfolio.name, retired: portfolio.retired),
              selection: $portfolios)
          }
        }
      }
      if original != nil {
        Button(L10n.text("Gruppe löschen …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(
      L10n.text("Kontengruppe löschen?"), isPresented: $deleting, titleVisibility: .visible
    ) {
      Button(L10n.text("Gruppe löschen"), role: .destructive, action: delete)
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: {
      Text(L10n.text("Die Konten, Depots und ihre Buchungen bleiben im Portfolio."))
    }
  }

  private func member(_ id: String, selection: Binding<Set<String>>) -> Binding<Bool> {
    Binding(
      get: { selection.wrappedValue.contains(id) },
      set: { included in
        if included { selection.wrappedValue.insert(id) } else { selection.wrappedValue.remove(id) }
      })
  }

  private func memberRow(
    _ target: LedgerDetailTarget, name: String, selection: Binding<Set<String>>
  ) -> some View {
    let id: String
    switch target {
    case .account(let value), .portfolio(let value): id = value
    }
    return HStack {
      Toggle(name, isOn: member(id, selection: selection))
      Spacer(minLength: 8)
      if selection.wrappedValue.contains(id) {
        TextField(
          L10n.text("Anteil für %@ in Prozent", name),
          text: Binding(get: { weights[target] }, set: { weights[target] = $0 }),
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
          throw ViewInputError(L10n.text("Wähle mindestens ein Konto oder Depot aus."))
        }
        let currentAccounts = document.accounts.filter { accounts.contains($0.id) }.map(\.id)
        let currentPortfolios = document.portfolios.filter { portfolios.contains($0.id) }.map(\.id)
        guard currentAccounts.count == accounts.count, currentPortfolios.count == portfolios.count
        else {
          throw ViewInputError(
            L10n.text("Mindestens ein ausgewähltes Konto oder Depot fehlt inzwischen."))
        }
        var groups = document.portfolioGroups ?? []
        if let original, !groups.contains(original) {
          throw ViewInputError(L10n.text("Diese Kontengruppe wurde inzwischen geändert."))
        }
        var row = original ?? PortfolioGroup(id: id, name: name, portfolioIds: [], accountIds: [])
        row.name = name
        if Set(row.portfolioIds) != portfolios { row.portfolioIds = currentPortfolios }
        if Set(row.accountIds) != accounts { row.accountIds = currentAccounts }
        try weights.apply(to: &row, in: document)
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
          throw ViewInputError(L10n.text("Diese Kontengruppe wurde inzwischen geändert."))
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
