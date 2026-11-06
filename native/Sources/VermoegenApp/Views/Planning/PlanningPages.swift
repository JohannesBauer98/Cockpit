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
      title: "Watchlists", subtitle: L10n.text("Follow securities in personal lists.")
    ) {
      Button {
        editing = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Add watchlist"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    QuoteUpdateProgress(model: model)
    DataWarnings(title: L10n.text("Quote Update Notes"), messages: model.quoteWarnings)
    if model.document.watchlists.isEmpty {
      Panel {
        EmptyPanel(
          L10n.text("No watchlists"),
          L10n.text("Create a list for securities you want to follow."),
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
                subtitle: L10n.text("Visible securities: %@", String(members.count))
              ) {
                EditButton(label: L10n.text("Edit %@", list.name)) {
                  editing = EditableItem(row: list)
                }
              }
              SelectionQuoteUpdateMenu(
                model: model, securities: members,
                title: L10n.text("Quotes for this watchlist"))
              if members.isEmpty {
                Text(
                  list.securityIds.isEmpty
                    ? L10n.text("No securities assigned yet.")
                    : L10n.text("No visible securities.")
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
      title: row == nil ? L10n.text("Add watchlist") : L10n.text("Edit watchlist"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Section(L10n.text("%@ selected", String(members.count))) {
        SearchField(placeholder: L10n.text("Search for a security"), value: $search)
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
        Button(L10n.text("Delete watchlist …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete watchlist?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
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
  ("PURCHASE_OR_DELIVERY", L10n.text("Security purchase or inbound delivery")),
  ("DEPOSIT", L10n.text("Deposit")),
  ("REMOVAL", L10n.text("Withdrawal")), ("INTEREST", L10n.text("Interest")),
]

struct PlansPage: View {
  @ObservedObject var model: AppModel
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var schedule: InvestmentPlan?

  var body: some View {
    PageTitle(
      title: L10n.text("Investment Plans"),
      subtitle: L10n.text("Manage recurring purchases and account transactions.")
    ) {
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Add investment plan"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Investment Plans"), L10n.text("Review dates and generate due transactions")
        ).padding(
          [.top, .horizontal], 14)
        if model.document.plans.isEmpty {
          EmptyPanel(
            L10n.text("No investment plans"),
            L10n.text("Create an investment plan to record recurring transactions."),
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
      TableColumn(L10n.text("Investment plan")) { row in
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
      TableColumn(L10n.text("Start date")) { row in Text(WorkbenchFormat.dayLabel(row.start)) }.width(
        min: 74, ideal: 92)
      TableColumn(L10n.text("Interval")) { row in
        Text(
          row.interval > 100
            ? L10n.text("Every %@ wk.", String(row.interval - 100))
            : L10n.text("Every %@ mo.", String(row.interval)))
      }.width(min: 69, ideal: 89)
      TableColumn(L10n.text("Amount")) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, currency(row))).monospacedDigit()
      }.width(min: 72)
      TableColumn(L10n.text("Executions")) { row in
        Text(String(row.transactionIds.count)).monospacedDigit()
      }.width(min: 69)
      TableColumn(" ") { row in
        HStack {
          Button {
            schedule = row
          } label: {
            Image(systemName: "calendar")
          }.buttonStyle(.borderless).help(L10n.text("Check due dates"))
          EditButton(label: L10n.text("Edit investment plan")) { editor = EditableItem(row: row) }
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
      title: row == nil ? L10n.text("Add investment plan") : L10n.text("Edit investment plan"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Transaction type"), selection: $type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if type == "PURCHASE_OR_DELIVERY" {
        Picker(L10n.text("Security"), selection: $security) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker(L10n.text("Portfolio"), selection: $portfolio) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker(L10n.text("Account"), selection: $account) {
        Text(
          type == "PURCHASE_OR_DELIVERY"
            ? L10n.text("Inbound delivery without an account transaction") : L10n.text("Please select")
        )
        .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker(L10n.text("Start date"), selection: $date, displayedComponents: .date)
      Stepper(L10n.text("Interval: %@", String(interval)), value: $interval, in: 1...99)
      Picker(L10n.text("Time unit"), selection: $weekly) {
        Text(L10n.text("Months")).tag(false)
        Text(L10n.text("Weeks")).tag(true)
      }
      TextField(L10n.text("Amount in account currency"), text: $amount)
      if type == "PURCHASE_OR_DELIVERY" {
        TextField(L10n.text("Fees included in amount"), text: $fees)
      }
      TextField(L10n.text("Taxes included in amount"), text: $taxes)
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...3)
      Toggle(L10n.text("Generate due transactions automatically"), isOn: $autoGenerate)
      if autoGenerate {
        Text(L10n.text("When you open this file and daily while it remains open."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if row != nil {
        Button(L10n.text("Delete investment plan …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete investment plan?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    } message: {
      Text(L10n.text("Existing transactions remain in the transaction journal."))
    }
  }

  private func save() {
    if model.updateDocument(
      "Sparplan gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let purchase = type == "PURCHASE_OR_DELIVERY"
        let amount = try cents(self.amount, label: L10n.text("Amount"))
        let fees = try cents(
          purchase ? self.fees : "0", label: L10n.text("Fees"), defaultZero: true)
        let taxes = try cents(self.taxes, label: L10n.text("Taxes"), defaultZero: true)
        guard (WorkbenchFormat.decimal(amount) ?? 0) > 0,
          (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0)
            <= (WorkbenchFormat.decimal(amount) ?? 0)
        else {
          throw ViewInputError(
            L10n.text("The amount must be positive and cover fees and taxes."))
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
      throw ViewInputError(L10n.text("%@ must be accurate to the cent.", label))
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
      title: L10n.text("Run investment plan"), subtitle: row.name, error: error,
      actionTitle: L10n.text("Generate transactions"), cancel: { dismiss() }, submit: save
    ) {
      DatePicker(L10n.text("Dates through"), selection: $until, displayedComponents: .date)
      Button(L10n.text("Check due dates"), action: preview)
      if checked {
        if dates.isEmpty {
          Text(L10n.text("No executions are due.")).foregroundStyle(.secondary)
        } else {
          Section(L10n.text("Due dates: %@", String(dates.count))) {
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
        throw ViewInputError(L10n.text("The database is unavailable."))
      }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == row.id }) == row
      else {
        throw ViewInputError(
          L10n.text(
            "The portfolio or investment plan changed. Reopen this window."))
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
      error = L10n.text("Check the due dates first.")
      return
    }
    guard snapshot.until == WorkbenchFormat.iso(until),
      snapshot.isCurrent(
        document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady)
    else {
      error = L10n.text(
        "The portfolio or investment plan changed since the preview. Check again.")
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
              "The portfolio or investment plan changed since the preview. Check again."
            ))
        }
        guard let index = document.plans.firstIndex(where: { $0.id == row.id }) else {
          throw ViewInputError(L10n.text("The investment plan is missing."))
        }
        let result = try generatePlanTransactions(
          document, planId: row.id, until: WorkbenchFormat.iso(until),
          allocateId: { UUID().uuidString })
        guard result.dates == dates else {
          throw ViewInputError(
            L10n.text("The due dates changed. Check them again."))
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
