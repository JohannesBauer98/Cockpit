import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct AccountsPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  package let edit: (NativeEditor) -> Void
  package let openDetail: (LedgerDetailTarget) -> Void
  package let openBookings: (LedgerDetailTarget) -> Void
  package let openAllBookings: () -> Void
  package let createBooking: (BookingContext) -> Void
  @State private var completed: Key?
  @State private var report: LedgerBalancesReport?
  @State private var error: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let date: String
  }

  private enum LedgerRow<Entry: Identifiable>: Identifiable {
    case entry(Entry)
    case total

    enum ID: Hashable {
      case entry(Entry.ID)
      case total
    }

    var id: ID {
      switch self {
      case .entry(let entry): .entry(entry.id)
      case .total: .total
      }
    }

    var value: Entry? {
      if case .entry(let entry) = self { return entry }
      return nil
    }
  }

  private var key: Key {
    Key(document: DocumentStamp(model), date: FeatureModel.day(model.valuationDate))
  }

  package var body: some View {
    let key = key
    let loading = previewsReportLoading || completed != key
    let report = loading ? nil : report
    let currency = model.document.baseCurrency
    let accounts = visibility.accounts(in: model.document)
    let portfolios = visibility.portfolios(in: model.document)
    PageTitle(
      title: L10n.text("Accounts & Portfolios"),
      subtitle: L10n.text("Account balances and portfolio values as of the selected date.")
    ) {
      Button { createBooking(BookingContext()) } label: {
        Label(L10n.text("Record Transaction"), systemImage: "plus")
      }.cockpitProminentButtonStyle()
        .disabled(AssetVisibility.active.accounts(in: model.document).isEmpty
          && AssetVisibility.active.portfolios(in: model.document).isEmpty)
        .accessibilityIdentifier("accounts.record-transaction")
    }
    if !loading, let error {
      DataWarnings(title: L10n.text("Could not calculate balances"), messages: [error])
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Accounts"),
          subtitle: L10n.text(
            "Balances in each account’s currency · Total includes inactive accounts")
        ) {
          Button {
            edit(.account(nil))
          } label: {
            Label(L10n.text("Add account"), systemImage: "plus")
          }
        }.padding([.top, .horizontal], 14)
        if model.document.accounts.isEmpty {
          EmptyPanel(
            L10n.text("No accounts"),
            L10n.text("Create an account for deposits, income or securities purchases."),
            symbol: "building.columns")
        } else {
          if accounts.isEmpty {
            EmptyPanel(
              L10n.text("No active accounts"),
              L10n.text("Show inactive accounts under Settings → General."),
              symbol: "building.columns")
          }
          if let report, report.cashValue == nil {
            balanceNotice(
              L10n.text("Exchange rates for the total balance are missing on the valuation date."))
          }
          accountTable(accounts, report: report, currency: currency, loading: loading)
        }
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Portfolios"),
          subtitle: L10n.text(
            "Securities value excluding reference accounts · Total includes inactive portfolios")
        ) {
          Button {
            edit(.portfolio(nil))
          } label: {
            Label(L10n.text("Add portfolio"), systemImage: "plus")
          }.accessibilityIdentifier("accounts.add-portfolio")
        }.padding([.top, .horizontal], 14)
        if model.document.portfolios.isEmpty {
          EmptyPanel(
            L10n.text("No portfolios"),
            L10n.text("Create a portfolio to manage securities positions."),
            symbol: "tray.full")
        } else {
          if portfolios.isEmpty {
            EmptyPanel(
              L10n.text("No active portfolios"),
              L10n.text("Show inactive portfolios under Settings → General."),
              symbol: "tray.full")
          }
          if let report, report.portfolioTotal == nil {
            balanceNotice(
              L10n.text(
                "Quotes or exchange rates for the total balance are missing on the valuation date.")
            )
          }
          portfolioTable(portfolios, report: report, currency: currency, loading: loading)
        }
      }
    }
    .task(id: key) { await load(key) }
    RecentLedgerBookings(document: model.document, stamp: key.document, openJournal: openAllBookings)
  }

  private func accountTable(
    _ accounts: [Account], report: LedgerBalancesReport?, currency: String, loading: Bool
  ) -> some View {
    let rows = accounts.map(LedgerRow<Account>.entry) + [.total]
    return SortableTable(rows, pinned: { $0.value == nil }) { sort in
      TableColumn(L10n.text("Account"), sortUsing: sort.text("name", { $0.value?.name })) { row in
        if let account = row.value {
          Button {
            openDetail(.account(account.id))
          } label: {
            Label(account.name, systemImage: "building.columns")
          }.buttonStyle(.plain)
        } else {
          Text(L10n.text("Total Balance")).fontWeight(.semibold)
        }
      }.width(min: 130, ideal: 220)
      TableColumn(L10n.text("Currency"), sortUsing: sort.text("currency", { $0.value?.currency })) {
        row in
        Text(row.value?.currency ?? currency).fontWeight(row.value == nil ? .semibold : .regular)
      }.width(min: 62, ideal: 82)
      TableColumn(
        L10n.text("Balance"),
        sortUsing: sort.decimal(
          "balance", { row in row.value.flatMap { report?.accountBalances[$0.id] } })
      ) { row in
        let amount = if let account = row.value { report?.accountBalances[account.id] }
          else { report?.cashValue }
        balance(amount, currency: row.value?.currency ?? currency, loading: loading,
          total: row.value == nil)
      }.width(min: 90, ideal: 125)
      TableColumn(
        L10n.text("Status"),
        sortUsing: sort.text(
          "status",
          { $0.value.map { $0.retired == true ? L10n.text("Inactive") : L10n.text("Active") } })
      ) { row in
        if let account = row.value { StatusPill(active: account.retired != true) }
      }.width(min: 65, ideal: 76)
      TableColumn(" ") { row in
        if let account = row.value {
          ledgerActions(.account(account.id), name: account.name, editor: .account(account))
        }
      }.width(min: 51, ideal: 62)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: balanceTableHeight(rows.count))
  }

  private func portfolioTable(
    _ portfolios: [Portfolio], report: LedgerBalancesReport?, currency: String, loading: Bool
  ) -> some View {
    let names = Dictionary(
      model.document.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let rows = portfolios.map(LedgerRow<Portfolio>.entry) + [.total]
    return SortableTable(rows, pinned: { $0.value == nil }) { sort in
      TableColumn(L10n.text("Portfolio"), sortUsing: sort.text("name", { $0.value?.name })) { row in
        if let portfolio = row.value {
          Button {
            openDetail(.portfolio(portfolio.id))
          } label: {
            Label(portfolio.name, systemImage: "tray.full")
          }.buttonStyle(.plain)
        } else {
          Text(L10n.text("Total Balance")).fontWeight(.semibold)
        }
      }.width(min: 130, ideal: 220)
      TableColumn(L10n.text("Currency"), sortUsing: sort.text("currency", { _ in currency })) {
        row in
        Text(currency).fontWeight(row.value == nil ? .semibold : .regular)
      }.width(min: 62, ideal: 82)
      TableColumn(
        L10n.text("Balance"),
        sortUsing: sort.decimal(
          "balance", { row in row.value.flatMap { report?.portfolioValues[$0.id] } })
      ) { row in
        let amount = if let portfolio = row.value { report?.portfolioValues[portfolio.id] }
          else { report?.portfolioTotal }
        balance(amount, currency: currency, loading: loading, total: row.value == nil)
      }.width(min: 90, ideal: 125)
      TableColumn(
        L10n.text("Reference Account"),
        sortUsing: sort.text("reference", { $0.value?.referenceAccountId.flatMap { names[$0] } })
      ) { row in
        if let portfolio = row.value {
          Text(portfolio.referenceAccountId.flatMap { names[$0] } ?? "—")
        }
      }.width(min: 112, ideal: 174)
      TableColumn(
        L10n.text("Status"),
        sortUsing: sort.text(
          "status",
          { $0.value.map { $0.retired == true ? L10n.text("Inactive") : L10n.text("Active") } })
      ) { row in
        if let portfolio = row.value { StatusPill(active: portfolio.retired != true) }
      }.width(min: 65, ideal: 76)
      TableColumn(" ") { row in
        if let portfolio = row.value {
          ledgerActions(
            .portfolio(portfolio.id), name: portfolio.name, editor: .portfolio(portfolio))
        }
      }.width(min: 51, ideal: 62)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: balanceTableHeight(rows.count))
  }

  private func balance(_ value: String?, currency: String, loading: Bool, total: Bool) -> some View {
    LoadingValueLabel(isLoading: loading, width: 68, height: 9, loadingLabel: L10n.text("Calculating values")) {
      FinancialValue(WorkbenchFormat.money(value, currency))
        .monospacedDigit().fontWeight(total ? .semibold : .regular)
    }
  }

  private func balanceNotice(_ message: String) -> some View {
    Text(message).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
  }

  private func balanceTableHeight(_ rowCount: Int) -> CGFloat {
    // Match the compact rows so the table doesn't draw stripes below the total.
    tableHeight(rowCount, rowHeight: 25)
  }

  private func load(_ key: Key) async {
    let document = model.document
    do {
      let result = try await calculateReport {
        try calculateLedgerBalances(document: document, date: key.date)
      }
      guard !Task.isCancelled, key == self.key else { return }
      report = result
      error = nil
    } catch {
      guard !Task.isCancelled, key == self.key else { return }
      report = nil
      self.error = error.localizedDescription
    }
    completed = key
  }

  private func ledgerActions(
    _ target: LedgerDetailTarget, name: String, editor: NativeEditor
  ) -> some View {
    HStack(spacing: 9) {
      Button {
        openBookings(target)
      } label: {
        Image(systemName: "list.bullet.rectangle")
      }.buttonStyle(.borderless)
        .help(L10n.text("Open transactions"))
        .accessibilityLabel(L10n.text("Open transactions for %@", name))
      EditButton(label: L10n.text("Edit %@", name)) { edit(editor) }
    }
  }

  package init(
    model: FeatureModel, edit: @escaping (NativeEditor) -> Void,
    openDetail: @escaping (LedgerDetailTarget) -> Void,
    openBookings: @escaping (LedgerDetailTarget) -> Void,
    openAllBookings: @escaping () -> Void, createBooking: @escaping (BookingContext) -> Void
  ) {
    self.model = model
    self.edit = edit
    self.openDetail = openDetail
    self.openBookings = openBookings
    self.openAllBookings = openAllBookings
    self.createBooking = createBooking
  }
}
