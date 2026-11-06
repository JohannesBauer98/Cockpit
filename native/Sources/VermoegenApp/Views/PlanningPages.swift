import Foundation
import PortfolioCore
import SwiftUI

struct WatchlistsPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  @Environment(\.assetVisibility) private var visibility
  @State private var editing: EditableItem<Watchlist>?

  var body: some View {
    PageTitle(
      title: "Watchlists", subtitle: L10n.text("Wertpapiere in persönlichen Listen beobachten.")
    ) {
      Button {
        editing = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Watchlist hinzufügen"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    QuoteUpdateProgress(model: model)
    DataWarnings(title: L10n.text("Hinweise zum Kursabruf"), messages: model.quoteWarnings)
    if model.document.watchlists.isEmpty {
      Panel {
        EmptyPanel(
          L10n.text("Keine Watchlists"),
          L10n.text("Erstelle eine Liste für Wertpapiere, die du verfolgen möchtest."),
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
              PanelTitle(
                title: list.name,
                subtitle: L10n.text("%@ sichtbare Wertpapiere", String(members.count))
              ) {
                EditButton(label: L10n.text("%@ bearbeiten", list.name)) {
                  editing = EditableItem(row: list)
                }
              }
              SelectionQuoteUpdateMenu(
                model: model, securities: members,
                title: L10n.text("Kurse dieser Watchlist"))
              if members.isEmpty {
                Text(
                  list.securityIds.isEmpty
                    ? L10n.text("Noch keine Wertpapiere zugeordnet.")
                    : L10n.text("Keine sichtbaren Wertpapiere.")
                )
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
      title: row == nil ? L10n.text("Watchlist hinzufügen") : L10n.text("Watchlist bearbeiten"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Section(L10n.text("%@ ausgewählt", String(members.count))) {
        SearchField(placeholder: L10n.text("Wertpapier suchen"), value: $search)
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
      if row != nil {
        Button(L10n.text("Watchlist löschen …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Watchlist löschen?"), isPresented: $deleting) {
      Button(L10n.text("Löschen"), role: .destructive, action: remove)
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
  ("PURCHASE_OR_DELIVERY", L10n.text("Wertpapierkauf oder Einlieferung")),
  ("DEPOSIT", L10n.text("Einlage")),
  ("REMOVAL", L10n.text("Entnahme")), ("INTEREST", L10n.text("Zinsen")),
]

struct PlansPage: View {
  @ObservedObject var model: AppModel
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var schedule: InvestmentPlan?

  var body: some View {
    PageTitle(
      title: L10n.text("Sparpläne"),
      subtitle: L10n.text("Regelmäßige Käufe und Kontobuchungen verwalten.")
    ) {
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Sparplan hinzufügen"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Sparpläne"), L10n.text("Termine prüfen und fällige Buchungen erzeugen")
        ).padding(
          [.top, .horizontal], 14)
        if model.document.plans.isEmpty {
          EmptyPanel(
            L10n.text("Keine Sparpläne"),
            L10n.text("Lege einen Sparplan an, um wiederkehrende Buchungen zu erfassen."),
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
      TableColumn(L10n.text("Sparplan")) { row in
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
      TableColumn(L10n.text("Beginn")) { row in Text(WorkbenchFormat.dayLabel(row.start)) }.width(
        min: 74, ideal: 92)
      TableColumn(L10n.text("Intervall")) { row in
        Text(
          row.interval > 100
            ? L10n.text("Alle %@ W.", String(row.interval - 100))
            : L10n.text("Alle %@ M.", String(row.interval)))
      }.width(min: 69, ideal: 89)
      TableColumn(L10n.text("Betrag")) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, currency(row))).monospacedDigit()
      }.width(min: 72)
      TableColumn(L10n.text("Ausführungen")) { row in
        Text(String(row.transactionIds.count)).monospacedDigit()
      }.width(min: 69)
      TableColumn(" ") { row in
        HStack {
          Button {
            schedule = row
          } label: {
            Image(systemName: "calendar")
          }.buttonStyle(.borderless).help(L10n.text("Fällige Termine prüfen"))
          EditButton(label: L10n.text("Sparplan bearbeiten")) { editor = EditableItem(row: row) }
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
      title: row == nil ? L10n.text("Sparplan hinzufügen") : L10n.text("Sparplan bearbeiten"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Buchungsart"), selection: $type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if type == "PURCHASE_OR_DELIVERY" {
        Picker(L10n.text("Wertpapier"), selection: $security) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker(L10n.text("Depot"), selection: $portfolio) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker(L10n.text("Konto"), selection: $account) {
        Text(
          type == "PURCHASE_OR_DELIVERY"
            ? L10n.text("Einlieferung ohne Kontobuchung") : L10n.text("Bitte wählen")
        )
        .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker(L10n.text("Beginn"), selection: $date, displayedComponents: .date)
      Stepper(L10n.text("Abstand: %@", String(interval)), value: $interval, in: 1...99)
      Picker(L10n.text("Zeiteinheit"), selection: $weekly) {
        Text(L10n.text("Monate")).tag(false)
        Text(L10n.text("Wochen")).tag(true)
      }
      TextField(L10n.text("Betrag in Kontowährung"), text: $amount)
      if type == "PURCHASE_OR_DELIVERY" {
        TextField(L10n.text("Gebühren im Betrag enthalten"), text: $fees)
      }
      TextField(L10n.text("Steuern im Betrag enthalten"), text: $taxes)
      TextField(L10n.text("Notiz"), text: $note, axis: .vertical).lineLimit(2...3)
      Toggle(L10n.text("Fällige Buchungen automatisch erzeugen"), isOn: $autoGenerate)
      if autoGenerate {
        Text(L10n.text("Beim Öffnen des Vermögens und täglich, solange es geöffnet ist."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if row != nil {
        Button(L10n.text("Sparplan löschen …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Sparplan löschen?"), isPresented: $deleting) {
      Button(L10n.text("Löschen"), role: .destructive, action: remove)
    } message: {
      Text(L10n.text("Bereits erzeugte Buchungen bleiben im Buchungsjournal."))
    }
  }

  private func save() {
    if model.updateDocument(
      "Sparplan gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let purchase = type == "PURCHASE_OR_DELIVERY"
        let amount = try cents(self.amount, label: L10n.text("Betrag"))
        let fees = try cents(
          purchase ? self.fees : "0", label: L10n.text("Gebühren"), defaultZero: true)
        let taxes = try cents(self.taxes, label: L10n.text("Steuern"), defaultZero: true)
        guard (WorkbenchFormat.decimal(amount) ?? 0) > 0,
          (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0)
            <= (WorkbenchFormat.decimal(amount) ?? 0)
        else {
          throw ViewInputError(
            L10n.text("Der Betrag muss positiv sein und Gebühren und Steuern abdecken."))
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
      throw ViewInputError(L10n.text("%@ muss auf Cent genau sein.", label))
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
      title: L10n.text("Sparplan ausführen"), subtitle: row.name, error: error,
      actionTitle: L10n.text("Buchungen erzeugen"), cancel: { dismiss() }, submit: save
    ) {
      DatePicker(L10n.text("Termine bis"), selection: $until, displayedComponents: .date)
      Button(L10n.text("Fällige Termine prüfen"), action: preview)
      if checked {
        if dates.isEmpty {
          Text(L10n.text("Keine fälligen Ausführungen.")).foregroundStyle(.secondary)
        } else {
          Section(L10n.text("%@ fällige Termine", String(dates.count))) {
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
      guard model.databaseReady else {
        throw ViewInputError(L10n.text("Die Datenbank ist nicht verfügbar."))
      }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == row.id }) == row
      else {
        throw ViewInputError(
          L10n.text(
            "Das Portfolio oder der Sparplan wurde geändert. Bitte das Fenster erneut öffnen."))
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
      error = L10n.text("Prüfe zuerst die fälligen Termine.")
      return
    }
    guard snapshot.until == WorkbenchFormat.iso(until),
      snapshot.isCurrent(
        document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady)
    else {
      error = L10n.text(
        "Das Portfolio oder der Sparplan wurde seit der Vorschau geändert. Bitte erneut prüfen.")
      return
    }
    if model.updateDocument(
      "Sparplanbuchungen erzeugt",
      { document in
        guard
          snapshot.isCurrent(
            document: document, identity: model.documentIdentity,
            revision: model.documentRevision, databaseReady: model.databaseReady)
        else {
          throw ViewInputError(
            L10n.text(
              "Das Portfolio oder der Sparplan wurde seit der Vorschau geändert. Bitte erneut prüfen."
            ))
        }
        guard let index = document.plans.firstIndex(where: { $0.id == row.id }) else {
          throw ViewInputError(L10n.text("Der Sparplan fehlt."))
        }
        let result = try generatePlanTransactions(
          document, planId: row.id, until: WorkbenchFormat.iso(until),
          allocateId: { UUID().uuidString })
        guard result.dates == dates else {
          throw ViewInputError(
            L10n.text("Die fälligen Termine haben sich geändert. Prüfe die Termine erneut."))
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
