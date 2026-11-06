import Foundation
import PortfolioCore
import SwiftUI

struct WatchlistsPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  @Environment(\.assetVisibility) private var visibility
  @State private var editing: EditableItem<Watchlist>?

  var body: some View {
    PageTitle(title: "Watchlists", subtitle: "Wertpapiere in persönlichen Listen beobachten.") {
      Button {
        editing = EditableItem(row: nil)
      } label: {
        Label("Watchlist hinzufügen", systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    QuoteUpdateProgress(model: model)
    DataWarnings(title: "Hinweise zum Kursabruf", messages: model.quoteWarnings)
    if model.document.watchlists.isEmpty {
      Panel {
        EmptyPanel(
          "Keine Watchlists", "Erstelle eine Liste für Wertpapiere, die du verfolgen möchtest.",
          symbol: "star")
      }
    } else {
      let securities = Dictionary(
        visibility.securities(in: model.document).map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first })
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], alignment: .leading, spacing: 10
      ) {
        ForEach(model.document.watchlists) { list in
          let members = list.securityIds.compactMap { securities[$0] }
          Panel {
            VStack(alignment: .leading, spacing: 8) {
              PanelTitle(title: list.name, subtitle: "\(members.count) sichtbare Wertpapiere") {
                EditButton(label: "\(list.name) bearbeiten") { editing = EditableItem(row: list) }
              }
              SelectionQuoteUpdateMenu(
                model: model, securities: members,
                title: "Kurse dieser Watchlist")
              if members.isEmpty {
                Text(list.securityIds.isEmpty
                  ? "Noch keine Wertpapiere zugeordnet." : "Keine sichtbaren Wertpapiere.")
                  .font(.caption).foregroundStyle(.secondary)
              }
              ForEach(members) { item in
                Button {
                  onSecurity(item.id)
                } label: {
                  Label(assetStatusLabel(item.name, retired: item.retired), systemImage: "arrow.up.right")
                }.buttonStyle(.link).lineLimit(1)
              }
              Spacer(minLength: 0)
            }.padding(12)
          }
        }
      }
    }
    Color.clear.frame(height: 0).sheet(item: $editing) { item in
      WatchlistSheet(row: item.row, model: model)
    }
  }
}

private struct WatchlistSheet: View {
  let row: Watchlist?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var members: Set<String>
  @State private var search = ""
  @State private var error: String?
  @State private var deleting = false

  init(row: Watchlist?, model: AppModel) {
    self.row = row
    self.model = model
    _name = State(initialValue: row?.name ?? "")
    _members = State(initialValue: Set(row?.securityIds ?? []))
  }

  var body: some View {
    SheetLayout(
      title: row == nil ? "Watchlist hinzufügen" : "Watchlist bearbeiten", subtitle: nil,
      error: error, actionTitle: "Speichern", cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Section("\(members.count) ausgewählt") {
        AssetVisibilityToggle()
        SearchField(placeholder: "Wertpapier suchen", value: $search)
        ForEach(
          visibility.securities(in: model.document).filter {
            search.isEmpty || $0.name.localizedStandardContains(search)
              || $0.isin?.localizedStandardContains(search) == true
          }
        ) { item in
          Toggle(
            assetStatusLabel(item.name, retired: item.retired),
            isOn: Binding(
              get: { members.contains(item.id) },
              set: { selected in
                if selected { members.insert(item.id) } else { members.remove(item.id) }
              })
          ).toggleStyle(.checkbox)
        }
      }
      if row != nil { Button("Watchlist löschen …", role: .destructive) { deleting = true } }
    }
    .confirmationDialog("Watchlist löschen?", isPresented: $deleting) {
      Button("Löschen", role: .destructive, action: remove)
    }
  }

  private func save() {
    if model.updateDocument(
      "Watchlist gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let ids = (row?.securityIds ?? []).filter { members.contains($0) }
        let newIds = document.securities.map(\.id).filter {
          members.contains($0) && !ids.contains($0)
        }
        upsert(
          Watchlist(id: row?.id ?? UUID().uuidString, name: name, securityIds: ids + newIds),
          in: &document.watchlists)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Watchlist gelöscht", { $0.watchlists.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private let planTypes = [
  ("PURCHASE_OR_DELIVERY", "Wertpapierkauf oder Einlieferung"), ("DEPOSIT", "Einlage"),
  ("REMOVAL", "Entnahme"), ("INTEREST", "Zinsen"),
]

struct PlansPage: View {
  @ObservedObject var model: AppModel
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var schedule: InvestmentPlan?

  var body: some View {
    PageTitle(title: "Sparpläne", subtitle: "Regelmäßige Käufe und Kontobuchungen verwalten.") {
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label("Sparplan hinzufügen", systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle("Sparpläne", "Termine prüfen und fällige Buchungen erzeugen").padding(
          [.top, .horizontal], 14)
        if model.document.plans.isEmpty {
          EmptyPanel(
            "Keine Sparpläne", "Lege einen Sparplan an, um wiederkehrende Buchungen zu erfassen.",
            symbol: "calendar.badge.clock")
        } else {
          table
        }
      }
    }
    .sheet(item: $editor) { item in PlanSheet(row: item.row, model: model) }
    .sheet(item: $schedule) { row in ScheduleSheet(row: row, model: model) }
  }

  private var table: some View {
    Table(model.document.plans) {
      TableColumn("Sparplan") { row in
        Button {
          schedule = row
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(row.name).fontWeight(.medium).lineLimit(1)
            Text(
              planTypes.first { $0.0 == (row.type ?? "PURCHASE_OR_DELIVERY") }?.1 ?? row.type ?? "—"
            ).font(.caption2).foregroundStyle(.secondary)
          }
        }.buttonStyle(.plain)
      }.width(min: 130, ideal: 210)
      TableColumn("Beginn") { row in Text(WorkbenchFormat.dayLabel(row.start)) }.width(
        min: 74, ideal: 92)
      TableColumn("Intervall") { row in
        Text(row.interval > 100 ? "Alle \(row.interval - 100) W." : "Alle \(row.interval) M.")
      }.width(min: 69, ideal: 89)
      TableColumn("Betrag") { row in
        FinancialValue(WorkbenchFormat.money(row.amount, currency(row))).monospacedDigit()
      }.width(min: 72)
      TableColumn("Ausführungen") { row in Text(String(row.transactionIds.count)).monospacedDigit()
      }.width(min: 69)
      TableColumn(" ") { row in
        HStack {
          Button {
            schedule = row
          } label: {
            Image(systemName: "calendar")
          }.buttonStyle(.borderless).help("Fällige Termine prüfen")
          EditButton(label: "Sparplan bearbeiten") { editor = EditableItem(row: row) }
        }
      }.width(52)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(model.document.plans.count, rowHeight: 36))
  }

  private func currency(_ row: InvestmentPlan) -> String {
    let account =
      row.accountId
      ?? model.document.portfolios.first { $0.id == row.portfolioId }?.referenceAccountId
    return model.document.accounts.first { $0.id == account }?.currency
      ?? model.document.baseCurrency
  }
}

struct PlanSheet: View {
  let row: InvestmentPlan?
  private let launch: SecurityPlanLaunch?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var type: String
  @State private var account: String
  @State private var portfolio: String
  @State private var security: String
  @State private var date: Date
  @State private var interval: Int
  @State private var weekly: Bool
  @State private var amount: String
  @State private var fees: String
  @State private var taxes: String
  @State private var note: String
  @State private var autoGenerate: Bool
  @State private var error: String?
  @State private var deleting = false

  init(row: InvestmentPlan?, model: AppModel, launch: SecurityPlanLaunch? = nil) {
    self.row = row
    self.model = model
    self.launch = launch
    _name = State(initialValue: row?.name ?? "")
    _type = State(initialValue: row?.type ?? "PURCHASE_OR_DELIVERY")
    _account = State(initialValue: row?.accountId ?? "")
    _portfolio = State(initialValue: row?.portfolioId ?? "")
    let selectedSecurity = launch?.security(in: model.document, project: model.documentIdentity)
    _security = State(initialValue: row?.securityId ?? selectedSecurity?.id ?? "")
    _date = State(initialValue: WorkbenchFormat.day(row?.start) ?? Date())
    _interval = State(initialValue: (row?.interval ?? 1) % 100)
    _weekly = State(initialValue: (row?.interval ?? 1) > 100)
    _amount = State(initialValue: row?.amount ?? "")
    _fees = State(initialValue: row?.fees ?? "")
    _taxes = State(initialValue: row?.taxes ?? "")
    _note = State(initialValue: row?.note ?? "")
    _autoGenerate = State(initialValue: row?.autoGenerate ?? false)
  }

  var body: some View {
    SheetLayout(
      title: row == nil ? "Sparplan hinzufügen" : "Sparplan bearbeiten", subtitle: nil,
      error: error, actionTitle: "Speichern", cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker("Buchungsart", selection: $type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if type == "PURCHASE_OR_DELIVERY" {
        AssetVisibilityToggle()
        Picker("Wertpapier", selection: $security) {
          Text("Bitte wählen").tag("")
          ForEach(visibility.securities(in: model.document, retaining: [security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker("Depot", selection: $portfolio) {
          Text("Bitte wählen").tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker("Konto", selection: $account) {
        Text(type == "PURCHASE_OR_DELIVERY" ? "Einlieferung ohne Kontobuchung" : "Bitte wählen")
          .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker("Beginn", selection: $date, displayedComponents: .date)
      Stepper("Abstand: \(interval)", value: $interval, in: 1...99)
      Picker("Zeiteinheit", selection: $weekly) {
        Text("Monate").tag(false)
        Text("Wochen").tag(true)
      }
      TextField("Betrag in Kontowährung", text: $amount)
      if type == "PURCHASE_OR_DELIVERY" { TextField("Gebühren im Betrag enthalten", text: $fees) }
      TextField("Steuern im Betrag enthalten", text: $taxes)
      TextField("Notiz", text: $note, axis: .vertical).lineLimit(2...3)
      Toggle("Fällige Buchungen automatisch erzeugen", isOn: $autoGenerate)
      if autoGenerate {
        Text("Beim App-Start und täglich bei geöffneter App.").font(.caption).foregroundStyle(
          .secondary)
      }
      if row != nil { Button("Sparplan löschen …", role: .destructive) { deleting = true } }
    }
    .confirmationDialog("Sparplan löschen?", isPresented: $deleting) {
      Button("Löschen", role: .destructive, action: remove)
    } message: {
      Text("Bereits erzeugte Buchungen bleiben im Buchungsjournal.")
    }
  }

  private func save() {
    if model.updateDocument(
      "Sparplan gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let purchase = type == "PURCHASE_OR_DELIVERY"
        let amount = try cents(self.amount, label: "Betrag")
        let fees = try cents(purchase ? self.fees : "0", label: "Gebühren", defaultZero: true)
        let taxes = try cents(self.taxes, label: "Steuern", defaultZero: true)
        guard (WorkbenchFormat.decimal(amount) ?? 0) > 0,
          (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0)
            <= (WorkbenchFormat.decimal(amount) ?? 0)
        else {
          throw ViewInputError("Der Betrag muss positiv sein und Gebühren und Steuern abdecken.")
        }
        let plan = InvestmentPlan(
          id: row?.id ?? UUID().uuidString, name: name, note: optional(note),
          securityId: purchase ? optional(security) : nil,
          portfolioId: purchase ? optional(portfolio) : nil, accountId: optional(account),
          autoGenerate: autoGenerate, start: WorkbenchFormat.iso(date) + "T00:00",
          interval: interval + (weekly ? 100 : 0), amount: amount, fees: fees, taxes: taxes,
          type: type, transactionIds: row?.transactionIds ?? [], sourcePath: row?.sourcePath)
        try applyInvestmentPlanDraft(
          plan, launch: launch, project: model.documentIdentity, to: &document)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func cents(_ value: String, label: String, defaultZero: Bool = false) throws -> String {
    let amount = try WorkbenchFormat.localizedDecimal(
      defaultZero && value.isEmpty ? "0" : value, label: label)
    if amount.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) == nil {
      throw ViewInputError("\(label) muss auf Cent genau sein.")
    }
    return amount
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Sparplan gelöscht", { $0.plans.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private struct ScheduleSheet: View {
  let row: InvestmentPlan
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var until = Date()
  @State private var dates: [String] = []
  @State private var checked = false
  @State private var snapshot: PlanPreviewSnapshot?
  @State private var openedIdentity: UUID
  @State private var error: String?

  init(row: InvestmentPlan, model: AppModel) {
    self.row = row
    self.model = model
    _openedIdentity = State(initialValue: model.documentIdentity)
  }

  var body: some View {
    SheetLayout(
      title: "Sparplan ausführen", subtitle: row.name, error: error,
      actionTitle: "Buchungen erzeugen", cancel: { dismiss() }, submit: save
    ) {
      DatePicker("Termine bis", selection: $until, displayedComponents: .date)
      Button("Fällige Termine prüfen", action: preview)
      if checked {
        if dates.isEmpty {
          Text("Keine fälligen Ausführungen.").foregroundStyle(.secondary)
        } else {
          Section("\(dates.count) fällige Termine") {
            ForEach(dates, id: \.self) { Text(WorkbenchFormat.dayLabel($0)).monospacedDigit() }
          }
        }
      }
    }.onChange(of: until) { _, _ in
      checked = false
      snapshot = nil
      dates = []
      error = nil
    }
  }

  private func preview() {
    do {
      guard model.databaseReady else { throw ViewInputError("Die Datenbank ist nicht verfügbar.") }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == row.id }) == row else {
        throw ViewInputError("Das Portfolio oder der Sparplan wurde geändert. Bitte das Fenster erneut öffnen.")
      }
      let captured = try PlanPreviewSnapshot.create(document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        planId: row.id, until: WorkbenchFormat.iso(until))
      snapshot = captured
      dates = captured.dates
      checked = true
      error = nil
    } catch let failure { snapshot = nil; checked = false; dates = []; error = failure.localizedDescription }
  }

  private func save() {
    guard checked, let snapshot, !dates.isEmpty else {
      error = "Prüfe zuerst die fälligen Termine."
      return
    }
    guard snapshot.until == WorkbenchFormat.iso(until), snapshot.isCurrent(document: model.document,
      identity: model.documentIdentity, revision: model.documentRevision, databaseReady: model.databaseReady) else {
      error = "Das Portfolio oder der Sparplan wurde seit der Vorschau geändert. Bitte erneut prüfen."
      return
    }
    if model.updateDocument(
      "Sparplanbuchungen erzeugt",
      { document in
        guard snapshot.isCurrent(document: document, identity: model.documentIdentity,
          revision: model.documentRevision, databaseReady: model.databaseReady) else {
          throw ViewInputError("Das Portfolio oder der Sparplan wurde seit der Vorschau geändert. Bitte erneut prüfen.")
        }
        guard let index = document.plans.firstIndex(where: { $0.id == row.id }) else {
          throw ViewInputError("Der Sparplan fehlt.")
        }
        let result = try generatePlanTransactions(
          document, planId: row.id, until: WorkbenchFormat.iso(until),
          allocateId: { UUID().uuidString })
        guard result.dates == dates else {
          throw ViewInputError(
            "Die fälligen Termine haben sich geändert. Prüfe die Termine erneut.")
        }
        document.transactions.append(contentsOf: result.transactions)
        document.plans[index].transactionIds = result.planTransactionIds
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
