import PortfolioCore
import SwiftUI

struct LedgerDetailPage: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @ObservedObject var model: AppModel
  let owner: LedgerDetailOwner
  let back: () -> Void
  let onSecurity: (String) -> Void
  let openAccount: (LedgerDetailTarget) -> Void
  let openBookings: (LedgerDetailTarget) -> Void
  let importBookings: (LedgerDetailTarget, LedgerImportFormat) -> Void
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
      Label(L10n.text("All accounts & portfolios"), systemImage: "chevron.left")
    }.buttonStyle(.borderless)
    switch owner {
    case .account(let account):
      heading(
        account.name, subtitle: L10n.text("Account · %@", account.currency), note: account.note,
        retired: account.retired == true)
    case .portfolio(let portfolio):
      heading(
        portfolio.name, subtitle: L10n.text("Portfolio"), note: portfolio.note,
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
          ProgressView(L10n.text("Calculating values")).frame(
            maxWidth: .infinity, minHeight: 100)
        } else if let error {
          DataWarnings(title: L10n.text("Could not calculate portfolio values"), messages: [error])
        } else if let report {
          PortfolioDetailPanel(
            portfolio: portfolio, report: report, document: model.document,
            onSecurity: onSecurity, openAccount: openAccount)
        }
      }
    }.task(id: key) { await load(key) }
  }

  @ViewBuilder private func heading(
    _ name: String, subtitle: String, note: String?, retired: Bool
  ) -> some View {
    let note = hidesFinancialValues ? nil : note.flatMap(optional)
    let stamp = DocumentStamp(model)
    PageTitle(title: name, subtitle: subtitle) {
      Button(L10n.text("Edit details")) { editOwner(from: stamp) }
      Menu {
        Button(L10n.text("Import CSV transactions …")) { launchImport(.csv, from: stamp) }
        Button(L10n.text("Import PDF statements …")) { launchImport(.pdf, from: stamp) }
      } label: {
        Label(L10n.text("Import transactions"), systemImage: "square.and.arrow.down")
      }
      Button {
        openBookings(owner.target)
      } label: {
        Label(L10n.text("Open transactions"), systemImage: "list.bullet.rectangle")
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

  private func launchImport(_ format: LedgerImportFormat, from stamp: DocumentStamp) {
    guard model.databaseReady, stamp == DocumentStamp(model) else { return }
    importBookings(owner.target, format)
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
      title: L10n.text("Account Balance"),
      value: WorkbenchFormat.money(
        overview?.balances.first { $0.accountId == account.id }?.balance, account.currency),
      detail: L10n.text("As of %@", WorkbenchFormat.dayLabel(model.options.date)),
      symbol: "wallet.bifold",
      featured: true)
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          title: L10n.text("Balance History"),
          subtitle: L10n.text("Daily balances in %@", account.currency)
        ) {
          PeriodPicker(model: model)
        }
        if let overview {
          WealthChart(
            points: overview.timeline, currency: account.currency, showCapital: false,
            valueLabel: L10n.text("Balance"), chartLabel: L10n.text("Balance History"))
        } else if let error {
          DataWarnings(title: L10n.text("Could not calculate account values"), messages: [error])
        } else {
          ProgressView(L10n.text("Calculating balance history"))
            .frame(maxWidth: .infinity, minHeight: 100)
        }
      }.padding(15)
    }
  }
}

private struct PortfolioDetailPanel: View {
  @Environment(\.assetVisibility) private var visibility
  let portfolio: Portfolio
  let report: LedgerDetailReport
  let document: PortfolioDocument
  let onSecurity: (String) -> Void
  let openAccount: (LedgerDetailTarget) -> Void

  var body: some View {
    let overview = report.overview
    let currency = overview.baseCurrency
    let securities = visibility.visibleSecurityIDs(in: document)
    let positions = report.positions.filter { securities.contains($0.id) }
    MetricCard(
      title: L10n.text("Portfolio value"),
      value: WorkbenchFormat.money(overview.securitiesValue, currency),
      detail: L10n.text(
        "As of %@ · Excludes reference account", WorkbenchFormat.dayLabel(overview.date)),
      symbol: "tray.full", featured: true)
    DataWarnings(
      title: L10n.text("Portfolio Valuation Notes"), messages: valuationWarnings(overview))
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Open Positions"),
          L10n.text(
            "Positions on valuation date: %@ · Report currency: %@", String(positions.count), currency)
        ).padding([.top, .horizontal], 14)
        if positions.isEmpty {
          EmptyPanel(
            L10n.text("No visible positions"),
            L10n.text("Check the valuation date or show inactive securities under Settings → General."))
        } else {
          PortfolioPositionsTable(
            positions: positions, currency: currency, document: document,
            onSecurity: onSecurity)
        }
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        if let account = document.accounts.first(where: { $0.id == portfolio.referenceAccountId }) {
          PanelTitle(
            title: L10n.text("Reference Account"),
            subtitle: L10n.text("Separate balance as of the valuation date")
          ) {
            Button(L10n.text("Open account")) { openAccount(.account(account.id)) }
          }
          HStack {
            Text(account.name)
            Spacer()
            FinancialValue(WorkbenchFormat.money(report.referenceBalance?.balance, account.currency))
              .monospacedDigit().fontWeight(.medium)
          }
          DataWarnings(
            title: L10n.text("Reference Account Notes"), messages: report.referenceWarnings)
        } else {
          PanelTitle(
            L10n.text("Reference Account"),
            portfolio.referenceAccountId == nil
              ? L10n.text("No reference account assigned")
              : L10n.text("The linked account is unavailable"))
        }
      }.padding(14)
    }
  }
}

private extension LedgerReportPosition {
  var sortShares: Decimal? { WorkbenchFormat.decimal(holding.shares) }
  var sortValue: Decimal? { WorkbenchFormat.decimal(metrics.value) }
  var sortCostBasis: Decimal? { WorkbenchFormat.decimal(metrics.costBasis) }
  var sortGain: Decimal? { WorkbenchFormat.decimal(metrics.gain) }
}

private struct PortfolioPositionsTable: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var sortOrder = [KeyPathComparator(\LedgerReportPosition.sortValue, order: .reverse)]
  @State private var privateSortOrder = [
    KeyPathComparator(\LedgerReportPosition.holding.name, comparator: .localizedStandard)
  ]
  let positions: [LedgerReportPosition]
  let currency: String
  let document: PortfolioDocument
  let onSecurity: (String) -> Void

  var body: some View {
    let tickers = Dictionary(
      document.securities.compactMap { security in security.ticker.map { (security.id, $0) } },
      uniquingKeysWith: { first, _ in first })
    let nameSort = KeyPathComparator(\LedgerReportPosition.holding.name, comparator: .localizedStandard)
    let sorting = Binding(
      get: { hidesFinancialValues ? privateSortOrder : sortOrder },
      set: { comparators in
        if hidesFinancialValues {
          let visibleComparators = comparators.filter {
            $0.keyPath != \LedgerReportPosition.sortValue
              && $0.keyPath != \LedgerReportPosition.sortCostBasis
          }
          if !visibleComparators.isEmpty { privateSortOrder = visibleComparators }
        } else {
          sortOrder = comparators
        }
      })
    let rows = positions.sorted(using: sorting.wrappedValue + [nameSort])
    Table(rows, sortOrder: sorting) {
      TableColumn(L10n.text("Security"), sortUsing: nameSort) { position in
        Button {
          onSecurity(position.id)
        } label: {
          HStack {
            SymbolTile(name: position.holding.name, code: tickers[position.id])
            Text(position.holding.name).fontWeight(.medium).lineLimit(1)
          }
        }.buttonStyle(.plain)
      }.width(min: 145, ideal: 205)
      TableColumn(
        L10n.text("Shares"),
        sortUsing: KeyPathComparator(\LedgerReportPosition.sortShares)
      ) { position in
        Text(WorkbenchFormat.number(position.holding.shares)).monospacedDigit()
      }.width(min: 52, ideal: 68)
      TableColumn(
        L10n.text("Market value (%@)", currency),
        sortUsing: KeyPathComparator(\LedgerReportPosition.sortValue)
      ) { position in
        FinancialValue(WorkbenchFormat.money(position.metrics.value, currency)).monospacedDigit()
      }.width(min: 96, ideal: 118)
      TableColumn(
        L10n.text("Cost basis (%@)", currency),
        sortUsing: KeyPathComparator(\LedgerReportPosition.sortCostBasis)
      ) { position in
        FinancialValue(WorkbenchFormat.money(position.metrics.costBasis, currency)).monospacedDigit()
      }.width(min: 96, ideal: 118)
      TableColumn(
        L10n.text("Gain (%@)", currency),
        sortUsing: KeyPathComparator(\LedgerReportPosition.sortGain)
      ) { position in
        Text(WorkbenchFormat.money(position.metrics.gain, currency)).monospacedDigit()
      }.width(min: 90, ideal: 112)
      TableColumn(
        L10n.text("Gain (%)"),
        sortUsing: KeyPathComparator(\LedgerReportPosition.metrics.gainPercent)
      ) { position in
        if !hidesFinancialValues, let help = position.gainPercentHelp {
          Text(position.gainPercentText).foregroundStyle(.secondary)
            .help(help).accessibilityLabel(help)
        } else {
          Text(position.gainPercentText).monospacedDigit()
            .foregroundStyle(WorkbenchFormat.percentColor(position.metrics.gainPercent))
        }
      }.width(min: 104, ideal: 122)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(positions.count, maxHeight: 330))
    if !hidesFinancialValues,
      positions.contains(where: { WorkbenchFormat.decimal($0.metrics.costBasis) == 0 })
    {
      Text(L10n.text("Gain as a percentage is unavailable when the cost basis is zero."))
        .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 14)
    }
  }
}
