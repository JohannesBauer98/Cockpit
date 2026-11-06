import PortfolioCore
import SwiftUI

struct LedgerDetailPage: View {
  @ObservedObject var model: AppModel
  let owner: LedgerDetailOwner
  let back: () -> Void
  let onSecurity: (String) -> Void
  let openAccount: (LedgerDetailTarget) -> Void
  let openBookings: (String) -> Void
  let edit: (NativeEditor) -> Void
  @State private var completed: Key?
  @State private var report: LedgerDetailReport?
  @State private var error: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let target: LedgerDetailTarget
    let options: OverviewOptions
  }

  private var key: Key {
    var options = model.options
    if case .portfolio = owner { options.from = options.date }
    return Key(document: DocumentStamp(model), target: owner.target, options: options)
  }

  var body: some View {
    let key = key
    Button(action: back) {
      Label("Alle Konten & Depots", systemImage: "chevron.left")
    }.buttonStyle(.borderless)
    switch owner {
    case .account(let account):
      heading(
        account.name, subtitle: "Konto · \(account.currency)", id: account.id, note: account.note,
        retired: account.retired == true)
    case .portfolio(let portfolio):
      heading(
        portfolio.name, subtitle: "Depot", id: portfolio.id, note: portfolio.note,
        retired: portfolio.retired == true)
    }
    Group {
      switch owner {
      case .account(let account):
        AccountDetailPanel(
          model: model, account: account, overview: completed == key ? report?.overview : nil,
          error: completed == key ? error : nil)
      case .portfolio(let portfolio):
        if completed != key {
          ProgressView("Werte werden berechnet").frame(maxWidth: .infinity, minHeight: 100)
        } else if let error {
          DataWarnings(title: "Depot konnte nicht berechnet werden", messages: [error])
        } else if let report {
          PortfolioDetailPanel(
            portfolio: portfolio, report: report, document: model.document,
            onSecurity: onSecurity, openAccount: openAccount)
        }
      }
    }.task(id: key) { await load(key) }
  }

  @ViewBuilder private func heading(
    _ name: String, subtitle: String, id: String, note: String?, retired: Bool
  ) -> some View {
    let note = note.flatMap(optional)
    let stamp = DocumentStamp(model)
    PageTitle(title: name, subtitle: subtitle) {
      Button("Stammdaten bearbeiten") { editOwner(from: stamp) }
      Button {
        openBookings(id)
      } label: {
        Label("Buchungen öffnen", systemImage: "list.bullet.rectangle")
      }.buttonStyle(.borderedProminent)
    }
    if retired || note != nil {
      HStack(alignment: .top, spacing: 10) {
        if retired { StatusPill(active: false) }
        if let note {
          Text(note).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
        }
      }
    }
  }

  private func editOwner(from stamp: DocumentStamp) {
    guard model.databaseReady, stamp == DocumentStamp(model),
      let current = owner.target.resolve(in: model.document)
    else { return }
    switch current {
    case .account(let account): edit(.account(account))
    case .portfolio(let portfolio): edit(.portfolio(portfolio))
    }
  }

  private func load(_ key: Key) async {
    let document = model.document
    do {
      let result = try await calculateReport {
        try calculateLedgerDetail(key.target, document: document, options: key.options)
      }
      guard !Task.isCancelled, model.databaseReady, key == self.key else { return }
      report = result
      error = nil
    } catch {
      guard !Task.isCancelled, model.databaseReady, key == self.key else { return }
      report = nil
      self.error = error.localizedDescription
    }
    completed = key
  }
}

private struct AccountDetailPanel: View {
  @ObservedObject var model: AppModel
  let account: Account
  let overview: Overview?
  let error: String?

  var body: some View {
    MetricCard(
      title: "Kontostand",
      value: WorkbenchFormat.money(
        overview?.balances.first { $0.accountId == account.id }?.balance, account.currency),
      detail: "Stand \(WorkbenchFormat.dayLabel(model.options.date))", symbol: "wallet.bifold",
      featured: true)
    DataWarnings(title: "Bewertungshinweise", messages: valuationWarnings(overview))
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(title: "Saldoverlauf", subtitle: "Tagessalden in \(account.currency)") {
          PeriodPicker(model: model)
        }
        if let overview {
          WealthChart(
            points: overview.timeline, currency: account.currency, showCapital: false,
            valueLabel: "Saldo", chartLabel: "Saldoverlauf")
        } else if let error {
          DataWarnings(title: "Konto konnte nicht berechnet werden", messages: [error])
        } else {
          ProgressView("Saldoverlauf wird berechnet")
            .frame(maxWidth: .infinity, minHeight: 100)
        }
      }.padding(15)
    }
  }
}

private struct PortfolioDetailPanel: View {
  let portfolio: Portfolio
  let report: LedgerDetailReport
  let document: PortfolioDocument
  let onSecurity: (String) -> Void
  let openAccount: (LedgerDetailTarget) -> Void

  var body: some View {
    let overview = report.overview
    let currency = overview.baseCurrency
    MetricCard(
      title: "Depotwert",
      value: WorkbenchFormat.money(overview.securitiesValue, currency),
      detail: "Stand \(WorkbenchFormat.dayLabel(overview.date)) · ohne Verrechnungskonto",
      symbol: "tray.full", featured: true)
    DataWarnings(title: "Bewertungshinweise zum Depot", messages: valuationWarnings(overview))
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          "Offene Positionen", "\(overview.holdings.count) Positionen zum Bewertungsstichtag"
        ).padding([.top, .horizontal], 14)
        HoldingsTable(
          holdings: overview.holdings, document: document, onSecurity: onSecurity)
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        if let account = document.accounts.first(where: { $0.id == portfolio.referenceAccountId }) {
          PanelTitle(title: "Verrechnungskonto", subtitle: "Separater Saldo zum Stichtag") {
            Button("Konto öffnen") { openAccount(.account(account.id)) }
          }
          HStack {
            Text(account.name)
            Spacer()
            Text(WorkbenchFormat.money(report.referenceBalance?.balance, account.currency))
              .monospacedDigit().fontWeight(.medium)
          }
          DataWarnings(title: "Hinweise zum Verrechnungskonto", messages: report.referenceWarnings)
        } else {
          PanelTitle(
            "Verrechnungskonto",
            portfolio.referenceAccountId == nil
              ? "Kein Verrechnungskonto hinterlegt"
              : "Das verknüpfte Konto ist nicht verfügbar")
        }
      }.padding(14)
    }
  }
}
