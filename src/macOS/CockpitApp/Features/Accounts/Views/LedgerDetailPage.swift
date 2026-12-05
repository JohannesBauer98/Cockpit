import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import SwiftUI

package struct LedgerDetailPage: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @ObservedObject package var model: FeatureModel
  package let owner: LedgerDetailOwner
  package let back: () -> Void
  package let onSecurity: (String) -> Void
  package let openAccount: (LedgerDetailTarget) -> Void
  package let openBookings: (LedgerDetailTarget) -> Void
  package let createBooking: (BookingContext) -> Void
  package let importBookings: (LedgerDetailTarget, LedgerImportFormat) -> Void
  package let edit: (NativeEditor) -> Void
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

  package var body: some View {
    let key = key
    let pending = previewsReportLoading || completed != key
    WorkbenchBackButton(L10n.text("All accounts & portfolios"), action: back)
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
          model: model, account: account, overview: pending ? nil : report?.overview,
          error: pending ? nil : error)
        recentBookings(key.document)
      case .portfolio(let portfolio):
        if !pending, let error {
          DataWarnings(title: L10n.text("Could not calculate portfolio values"), messages: [error])
          recentBookings(key.document)
        } else if pending || report != nil {
          PortfolioDetailPanel(
            portfolio: portfolio, report: pending ? nil : report, document: model.document,
            options: key.options,
            onSecurity: onSecurity, openAccount: openAccount
          ) {
            recentBookings(key.document)
          }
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
      detailActions(stamp: stamp, retired: retired)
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

  private func detailActions(stamp: DocumentStamp, retired: Bool) -> some View {
    HStack(spacing: 0) {
      importMenu(stamp: stamp)
      Divider().frame(height: 15).accessibilityHidden(true)
      Button { editOwner(from: stamp) } label: {
        Label(L10n.text("Edit"), systemImage: "pencil")
          .foregroundStyle(Color.primary)
          .padding(.horizontal, 12)
          .frame(minHeight: 28)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(L10n.text("Edit details"))
      .accessibilityLabel(L10n.text("Edit details"))
      .accessibilityIdentifier("accounts.edit-details")

      if !retired {
        Button {
          guard stamp == DocumentStamp(model) else { return }
          createBooking(BookingContext(owner: owner.target))
        } label: {
          Label(L10n.text("Record Transaction"), systemImage: "plus")
        }
        .cockpitProminentButtonStyle()
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("accounts.record-transaction")
        .padding(.leading, 3)
      }
    }
    .font(.subheadline.weight(.medium))
    .controlSize(.large)
    .padding(3)
    .background {
      Color.clear
        .cockpitGlass(in: Capsule(), fallback: WorkbenchStyle.panel)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .fixedSize(horizontal: true, vertical: false)
  }

  private func importMenu(stamp: DocumentStamp) -> some View {
    Menu {
      Button(L10n.text("Import CSV transactions …")) { launchImport(.csv, from: stamp) }
      Button(L10n.text("Import PDF statements …")) { launchImport(.pdf, from: stamp) }
    } label: {
      HStack(spacing: 6) {
        Label(L10n.text("Import", key: "menu.import"), systemImage: "tray.and.arrow.down")
          .foregroundStyle(Color.primary)
        Image(systemName: "chevron.down")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 12)
      .frame(minHeight: 28)
      .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .tint(.primary)
    .help(L10n.text("Import transactions"))
    .accessibilityLabel(L10n.text("Import transactions"))
  }

  private func recentBookings(_ stamp: DocumentStamp) -> some View {
    RecentLedgerBookings(document: model.document, stamp: stamp, scope: .owner(owner.target)) {
      openBookings(owner.target)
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

  package init(
    model: FeatureModel, owner: LedgerDetailOwner, back: @escaping () -> Void,
    onSecurity: @escaping (String) -> Void, openAccount: @escaping (LedgerDetailTarget) -> Void,
    openBookings: @escaping (LedgerDetailTarget) -> Void,
    createBooking: @escaping (BookingContext) -> Void,
    importBookings: @escaping (LedgerDetailTarget, LedgerImportFormat) -> Void,
    edit: @escaping (NativeEditor) -> Void
  ) {
    self.model = model
    self.owner = owner
    self.back = back
    self.onSecurity = onSecurity
    self.openAccount = openAccount
    self.openBookings = openBookings
    self.createBooking = createBooking
    self.importBookings = importBookings
    self.edit = edit
  }
}

package struct AccountDetailPanel: View {
  private let plotHeight: CGFloat = 185
  @ObservedObject package var model: FeatureModel
  package let account: Account
  package let overview: Overview?
  package let error: String?

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        ChartPanelHeader {
          VStack(alignment: .leading, spacing: 5) {
            Text(L10n.text("Account Balance"))
              .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
              .accessibilityAddTraits(.isHeader)
            LoadingValueLabel(isLoading: overview == nil && error == nil, width: 116, height: 16) {
              FinancialValue(WorkbenchFormat.money(
                overview?.balances.first { $0.accountId == account.id }?.balance, account.currency))
                .font(.system(size: 30, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
            }
            Text(L10n.text("As of %@", WorkbenchFormat.dayLabel(model.options.date)))
              .font(.caption).foregroundStyle(.secondary)
          }
        } controls: {
          PeriodPicker(model: model)
        }
        Divider()
        PanelTitle(L10n.text("Balance History"), L10n.text("Daily balances in %@", account.currency))
        if let overview {
          WealthChart(
            points: overview.timeline, currency: account.currency, showCapital: false,
            valueLabel: L10n.text("Balance"), chartLabel: L10n.text("Balance History"), chartHeight: plotHeight,
            carriesBalanceForward: true)
        } else if let error {
          DataWarnings(title: L10n.text("Could not calculate account values"), messages: [error])
        } else {
          ChartLoadingPlaceholder(height: plotHeight)
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
  }

  package init(
    model: FeatureModel, account: Account, overview: Overview? = nil, error: String? = nil
  ) {
    self.model = model
    self.account = account
    self.overview = overview
    self.error = error
  }
}

struct PortfolioDetailPanel<Activity: View>: View {
  @Environment(\.assetVisibility) private var visibility
  package let portfolio: Portfolio
  package let report: LedgerDetailReport?
  package let document: PortfolioDocument
  private let date: String
  private let currency: String
  package let onSecurity: (String) -> Void
  package let openAccount: (LedgerDetailTarget) -> Void
  private let activity: () -> Activity

  package var body: some View {
    let overview = report?.overview
    let currency = overview?.baseCurrency ?? self.currency
    let securities = visibility.visibleSecurityIDs(in: document)
    let positions = report?.positions.filter { securities.contains($0.id) } ?? []
    MetricCard(
      title: L10n.text("Portfolio value"),
      value: WorkbenchFormat.money(overview?.securitiesValue, currency),
      detail: L10n.text(
        "As of %@ · Excludes reference account", WorkbenchFormat.dayLabel(overview?.date ?? date)),
      symbol: "tray.full", featured: true, isLoading: report == nil)
      .overlay(alignment: .topTrailing) {
        PortfolioNotesButton(notes: PortfolioDetailNote.grouped(
          portfolio: valuationWarnings(overview), referenceAccount: report?.referenceWarnings ?? []))
          .padding(.top, 14).padding(.trailing, 54)
      }
    activity()
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Open Positions"),
          report == nil ? nil : L10n.text(
            "Positions on valuation date: %@ · Report currency: %@", String(positions.count),
            currency)
        ).padding([.top, .horizontal], 14)
        if report == nil {
          ReportTableLoading(titles: [L10n.text("Security"), L10n.text("Shares"),
            L10n.text("Market value (%@)", currency), L10n.text("Cost basis (%@)", currency),
            L10n.text("Gain (%@)", currency), L10n.text("Gain (%)")], rowCount: 6, rowHeight: 40)
        } else if positions.isEmpty {
          EmptyPanel(
            L10n.text("No visible positions"),
            L10n.text(
              "Check the valuation date or show inactive securities under Settings → General."))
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
            LoadingValueLabel(isLoading: report == nil, width: 68, height: 9,
              loadingLabel: L10n.text("Calculating values")) {
              FinancialValue(WorkbenchFormat.money(report?.referenceBalance?.balance, account.currency))
                .monospacedDigit().fontWeight(.medium)
            }
          }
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

  init(
    portfolio: Portfolio, report: LedgerDetailReport?, document: PortfolioDocument,
    options: OverviewOptions,
    onSecurity: @escaping (String) -> Void, openAccount: @escaping (LedgerDetailTarget) -> Void,
    @ViewBuilder activity: @escaping () -> Activity
  ) {
    self.portfolio = portfolio
    self.report = report
    self.document = document
    self.date = options.date
    self.currency = options.currency ?? document.baseCurrency
    self.onSecurity = onSecurity
    self.openAccount = openAccount
    self.activity = activity
  }
}

extension LedgerReportPosition {
  package var sortShares: Decimal? { WorkbenchFormat.decimal(holding.shares) }
  package var sortValue: Decimal? { WorkbenchFormat.decimal(metrics.value) }
  package var sortCostBasis: Decimal? { WorkbenchFormat.decimal(metrics.costBasis) }
  package var sortGain: Decimal? { WorkbenchFormat.decimal(metrics.gain) }
}

package struct PortfolioPositionsTable: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var pageIndex = 0
  @State private var pageSize = 15
  @State private var sortOrder = [
    KeyPathComparator(\LedgerReportPosition.sortValue, order: .reverse)
  ]
  @State private var privateSortOrder = [
    KeyPathComparator(\LedgerReportPosition.holding.name, comparator: .localizedStandard)
  ]
  package let positions: [LedgerReportPosition]
  package let currency: String
  package let document: PortfolioDocument
  package let onSecurity: (String) -> Void

  package var body: some View {
    let tickers = Dictionary(
      document.securities.compactMap { security in security.ticker.map { (security.id, $0) } },
      uniquingKeysWith: { first, _ in first })
    let nameSort = KeyPathComparator(
      \LedgerReportPosition.holding.name, comparator: .localizedStandard)
    let sorting = Binding(
      get: { hidesFinancialValues ? privateSortOrder : sortOrder },
      set: { comparators in
        if hidesFinancialValues {
          let visibleComparators = comparators.filter {
            $0.keyPath != \LedgerReportPosition.sortValue
              && $0.keyPath != \LedgerReportPosition.sortCostBasis
              && $0.keyPath != \LedgerReportPosition.sortGain
          }
          if !visibleComparators.isEmpty { privateSortOrder = visibleComparators }
        } else {
          sortOrder = comparators
        }
      })
    let rows = positions.sorted(using: sorting.wrappedValue + [nameSort])
    let page = PortfolioPositionsPage(
      totalCount: rows.count, pageSize: pageSize, requestedPage: pageIndex)
    Table(Array(rows[page.range]), sortOrder: sorting) {
      TableColumn(L10n.text("Security"), sortUsing: nameSort) { position in
        Button {
          onSecurity(position.id)
        } label: {
          HStack {
            SymbolTile(name: position.holding.name, code: tickers[position.id])
            Text(position.holding.name).fontWeight(.medium).lineLimit(1)
          }
        }.buttonStyle(.plain)
      }.width(min: 210, ideal: 330)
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
        FinancialValue(WorkbenchFormat.money(position.metrics.costBasis, currency))
          .monospacedDigit()
      }.width(min: 96, ideal: 118)
      TableColumn(
        L10n.text("Gain (%@)", currency),
        sortUsing: KeyPathComparator(\LedgerReportPosition.sortGain)
      ) { position in
        FinancialValue(WorkbenchFormat.money(position.metrics.gain, currency)).monospacedDigit()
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
      // SymbolTile is 34 pt tall; allow the native row insets and header as well.
      .frame(height: tableHeight(page.range.count, rowHeight: 44, maxHeight: .infinity))
      .onChange(of: rows.map(\.id)) { _, _ in pageIndex = 0 }
      .onChange(of: sorting.wrappedValue) { _, _ in pageIndex = 0 }
      .onChange(of: hidesFinancialValues) { _, _ in pageIndex = 0 }
      .onChange(of: pageSize) { _, _ in pageIndex = 0 }
    if positions.count > 10 {
      pagination(page)
    }
    if !hidesFinancialValues,
      positions.contains(where: { WorkbenchFormat.decimal($0.metrics.costBasis) == 0 })
    {
      Text(L10n.text("Gain as a percentage is unavailable when the cost basis is zero."))
        .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 14)
    }
  }

  private func pagination(_ page: PortfolioPositionsPage) -> some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 8) {
        Text(L10n.text("%@–%@ of %@ positions", String(page.range.lowerBound + 1),
          String(page.range.upperBound), String(page.totalCount)))
          .font(.callout).monospacedDigit()
        Spacer(minLength: 8)
        Picker(L10n.text("Per page"), selection: $pageSize) {
          Text("10").tag(10)
          Text("15").tag(15)
        }.fixedSize()
        Button { pageIndex = page.page - 1 } label: {
          Image(systemName: "chevron.left")
        }
        .disabled(page.page == 0)
        .accessibilityLabel(L10n.text("Previous page"))
        ForEach(page.pageNumbers, id: \.self) { index in
          pageButton(index, selected: index == page.page)
          .accessibilityLabel(L10n.text("Page %@ of %@", String(index + 1), String(page.pageCount)))
          .accessibilityAddTraits(index == page.page ? .isSelected : [])
        }
        Button { pageIndex = page.page + 1 } label: {
          Image(systemName: "chevron.right")
        }
        .disabled(page.page == page.pageCount - 1)
        .accessibilityLabel(L10n.text("Next page"))
      }.padding(14)
    }
  }

  @ViewBuilder private func pageButton(_ index: Int, selected: Bool) -> some View {
    let label = Text(String(index + 1)).monospacedDigit().frame(minWidth: 20)
    if selected {
      Button { pageIndex = index } label: { label }
        .cockpitProminentButtonStyle()
        .accessibilityAddTraits(.isSelected)
    } else {
      Button { pageIndex = index } label: { label }
        .buttonStyle(.bordered)
    }
  }

  package init(
    positions: [LedgerReportPosition], currency: String, document: PortfolioDocument,
    onSecurity: @escaping (String) -> Void
  ) {
    self.positions = positions
    self.currency = currency
    self.document = document
    self.onSecurity = onSecurity
  }
}
