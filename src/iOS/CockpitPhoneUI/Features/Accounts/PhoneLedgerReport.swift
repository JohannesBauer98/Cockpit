import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

/// The account detail always uses its own scope. Only the date and report
/// options come from the current workspace settings.
struct PhoneLedgerReport: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let owner: LedgerDetailOwner
  let push: (PhoneRoute) -> Void

  @State private var evaluation: Evaluation?
  @State private var positionSort = PositionSort.value
  @State private var positionAscending = false
  @State private var positionLimit = 40

  private enum PositionSort: String, CaseIterable, Identifiable {
    case name = "Security", shares = "Shares", value = "Market value", cost = "Cost Basis"
    case gain = "Absolute gain", percent = "Gain (%)"
    var id: Self { self }
    var comparator: TableColumnSort<LedgerReportPosition> {
      switch self {
      case .name: .text(rawValue, { $0.holding.name })
      case .shares: .decimal(rawValue, { $0.holding.shares })
      case .value: .decimal(rawValue, { $0.metrics.value })
      case .cost: .decimal(rawValue, { $0.metrics.costBasis })
      case .gain: .decimal(rawValue, { $0.metrics.gain })
      case .percent: .number(rawValue, financial: true, { $0.metrics.gainPercent })
      }
    }
  }

  private struct Request: Equatable {
    let stamp: DocumentStamp
    let target: LedgerDetailTarget
    let options: OverviewOptions
  }

  private struct Evaluation {
    let request: Request
    let result: Result<LedgerDetailReport, Error>
  }

  private var request: Request {
    var options = model.options
    if case .portfolio = owner { options.from = options.date }
    return Request(stamp: model.stamp, target: owner.target, options: options)
  }

  var body: some View {
    let request = request
    let result: Result<LedgerDetailReport, Error>? = previewsReportLoading ? nil : model.isPreview
      ? Result { try calculateLedgerDetail(request.target, document: model.document, options: request.options) }
      : evaluation.flatMap { $0.request == request ? $0.result : nil }

    Group {
      switch owner {
      case .account(let account):
        accountDetail(account, result: result)
        recentBookings
      case .portfolio(let portfolio):
        PhoneAction(title: L10n.text("Report settings"), symbol: "calendar", prominent: false) {
          push(.ledgerReportSettings)
        }
        switch result {
        case .success(let report): portfolioDetail(portfolio, report: report)
        case .failure(let error):
          DataWarnings(title: L10n.text("Could not calculate portfolio values"), messages: [error.localizedDescription])
          recentBookings
        case nil:
          PhoneCard {
            PhoneRow(title: L10n.text("Portfolio value"),
              detail: L10n.text("As of %@ · Excludes reference account", WorkbenchFormat.dayLabel(request.options.date)),
              symbol: "tray.full", isValueLoading: true)
          }
          recentBookings
          PhoneSection(L10n.text("Open Positions")) {
            PhoneCard { PhoneLoadingRows(count: 6, rowHeight: 54, loadingLabel: L10n.text("Calculating holdings")) }
          }
          referenceAccount(portfolio, report: nil)
        }
      }
    }
    .task(id: request) {
      guard !model.isPreview else { return }
      let document = model.document
      let result: Result<LedgerDetailReport, Error>
      do {
        result = .success(try await calculateReport {
          try calculateLedgerDetail(request.target, document: document, options: request.options)
        })
      } catch { result = .failure(error) }
      guard !Task.isCancelled, self.request == request else { return }
      evaluation = Evaluation(request: request, result: result)
    }
  }

  private var recentBookings: some View {
    PhoneRecentLedgerBookings(scope: .owner(owner.target), push: push)
  }

  @ViewBuilder private func accountDetail(_ account: Account, result: Result<LedgerDetailReport, Error>?) -> some View {
    let plotHeight: CGFloat = 218
    PhoneCard {
      PhoneSection(L10n.text("Balance History")) {
        Text(L10n.text("Daily balances in %@", account.currency))
          .font(.subheadline).foregroundStyle(.secondary)
        PhoneControlGroup {
          PhoneReportPeriodControl().accessibilityIdentifier("phone.ledger.period")
          PhoneChartReportSettingsButton { push(.ledgerReportSettings) }
        }
      }.padding(13)
      Divider().padding(.horizontal, 13)
      switch result {
      case .success(let report):
        let overview = report.overview
        PhoneRow(title: L10n.text("Account Balance"),
          detail: L10n.text("As of %@", WorkbenchFormat.dayLabel(overview.date)), symbol: "wallet.bifold",
          value: WorkbenchFormat.money(overview.balances.first { $0.accountId == account.id }?.balance, account.currency))
          .accessibilityIdentifier("phone.ledger.balance")
        WealthChart(points: overview.timeline, currency: account.currency, showCapital: false,
          valueLabel: L10n.text("Balance"), chartLabel: L10n.text("Balance History"), chartHeight: plotHeight,
          carriesBalanceForward: true)
          .padding([.horizontal, .bottom], 13)
      case .failure(let error):
        DataWarnings(title: L10n.text("Could not calculate account values"), messages: [error.localizedDescription])
          .padding(13)
      case nil:
        PhoneRow(title: L10n.text("Account Balance"),
          detail: L10n.text("As of %@", WorkbenchFormat.dayLabel(model.options.date)),
          symbol: "wallet.bifold", isValueLoading: true)
        ChartLoadingPlaceholder(height: plotHeight).padding([.horizontal, .bottom], 13)
      }
    }
    if case .success(let report)? = result {
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(report.overview))
    }
  }

  @ViewBuilder private func portfolioDetail(_ portfolio: Portfolio, report: LedgerDetailReport) -> some View {
    let overview = report.overview
    let currency = overview.baseCurrency
    let visible = visibility.visibleSecurityIDs(in: model.document)
    let eligible = report.positions.filter { visible.contains($0.id) }
    let column = positionSort.comparator
    let order: [TableColumnSort<LedgerReportPosition>] = hidden ? [PositionSort.name.comparator]
      : [positionAscending ? column : column.reversedOrder, PositionSort.name.comparator]
    let positions = sortedTableRows(eligible, using: order, hidingFinancialValues: hidden)
    PhoneCard {
      PhoneRow(title: L10n.text("Portfolio value"),
        detail: L10n.text("As of %@ · Excludes reference account", WorkbenchFormat.dayLabel(overview.date)),
        symbol: "tray.full", value: WorkbenchFormat.money(overview.securitiesValue, currency))
        .accessibilityIdentifier("phone.ledger.portfolio-value")
    }
    recentBookings
    PhoneSection(L10n.text("Open Positions")) {
      if positions.isEmpty {
        PhoneEmpty(title: L10n.text("No visible positions"), symbol: "briefcase")
      } else {
        PhoneCard {
          if !hidden {
            Menu {
              Picker(L10n.text("Sort by"), selection: $positionSort) {
                ForEach(PositionSort.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
              }
              Toggle(L10n.text("Ascending"), isOn: $positionAscending)
            } label: {
              Label(L10n.text("Sort by"), systemImage: "arrow.up.arrow.down").frame(minHeight: 44)
            }.padding(.horizontal, 13)
          }
          ForEach(positions.prefix(positionLimit)) { position in
            DisclosureGroup {
              FinancialContent(minHeight: 48) {
                PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(position.holding.shares))
                PhoneRow(title: L10n.text("Cost Basis"), value: WorkbenchFormat.money(position.metrics.costBasis, currency))
                PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(position.metrics.gain, currency))
                PhoneRow(title: L10n.text("Gain (%)"), detail: position.gainPercentHelp, value: position.gainPercentText)
              }
              Button { push(.security(position.id)) } label: {
                PhoneRow(title: L10n.text("Security Details"), symbol: "chart.line.uptrend.xyaxis", next: true)
              }.buttonStyle(.plain)
            } label: {
              PhoneRow(title: position.holding.name, value: WorkbenchFormat.money(position.metrics.value, currency))
            }
            .padding(.trailing, 13)
            .accessibilityIdentifier("phone.ledger.position.\(position.id)")
          }
        }
        if positions.count > positionLimit {
          PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { positionLimit += 40 }
        }
      }
    }
    referenceAccount(portfolio, report: report)
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    DataWarnings(title: L10n.text("Reference Account"), messages: report.referenceWarnings)
  }

  private func referenceAccount(_ portfolio: Portfolio, report: LedgerDetailReport?) -> some View {
    PhoneSection(L10n.text("Reference Account")) {
      if let account = model.document.accounts.first(where: { $0.id == portfolio.referenceAccountId }) {
        PhoneCard {
          Button { push(.account(account.id)) } label: {
            PhoneRow(title: account.name, detail: L10n.text("Separate balance as of the valuation date"),
              symbol: "building.columns", value: WorkbenchFormat.money(report?.referenceBalance?.balance, account.currency),
              next: true, isValueLoading: report == nil)
          }.buttonStyle(.plain).accessibilityIdentifier("phone.ledger.reference-account")
        }
      } else {
        PhoneEmpty(title: portfolio.referenceAccountId == nil ? L10n.text("No reference account assigned")
          : L10n.text("The linked account is unavailable"), symbol: "building.columns")
      }
    }
  }
}

/// Group reports use their saved members and weights independently of the main report scope.
struct PhoneGroupReport: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let group: PortfolioGroup
  let push: (PhoneRoute) -> Void
  @State private var showsReturn = false
  @State private var completed: Query?
  @State private var result: Result<Overview, Error>?

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let groupID: String
    let options: OverviewOptions
  }

  var body: some View {
    let base = model.options
    let query = Query(stamp: model.stamp, groupID: group.id,
      options: OverviewOptions(date: base.date, from: base.from, currency: base.currency, costMethod: base.costMethod))
    let current: Result<Overview, Error>? = previewsReportLoading ? nil
      : model.isPreview ? Result { try calculateGroupOverview(model.document, group: group, options: query.options) }
      : completed == query ? result : nil
    Group {
      members(overview: current.flatMap { try? $0.get() }, pending: current == nil)
      PhoneAction(title: L10n.text("Report settings"), symbol: "calendar", prominent: false) {
        push(.ledgerReportSettings)
      }
      DataWarnings(title: L10n.text("Notes on imported groups"),
        messages: model.document.warnings.filter { $0.hasPrefix("PP-Gruppe ") })
      if portfolioGroupHasSharedOwnerID(group, in: model.document) {
        PhoneMessages(title: L10n.text("Notes on imported groups"),
          messages: [L10n.text("An account and a portfolio share an ID. This group can only be saved in Cockpit.")],
          symbol: "exclamationmark.triangle")
      }
      switch current {
      case .success(let overview):
        DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
        PhoneSection(L10n.text("Group Performance")) {
          PhoneCard {
            PhoneRow(title: L10n.text("Group assets"), detail: WorkbenchFormat.dayLabel(overview.date),
              value: WorkbenchFormat.money(overview.totalValue, overview.baseCurrency))
            PhoneRow(title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency))
            PhoneRow(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency))
            PhoneRow(title: L10n.text("Time-Weighted Rate of Return"),
              detail: L10n.text("IRR %@", WorkbenchFormat.percent(overview.irr, signed: true)),
              value: WorkbenchFormat.percent(overview.twr, signed: true), sensitive: false)
            chartPicker
            WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: showsReturn)
              .padding(13)
          }
        }
        let holdings = visibility.visibleHoldings(overview.holdings, in: model.document)
        if !holdings.isEmpty {
          let rows = hidden ? holdings.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
          } : holdings
          PhoneSection(L10n.text("Group Holdings")) {
            PhoneCard {
              ForEach(Array(rows.enumerated()), id: \.offset) { _, holding in
                Button { push(.security(holding.securityId)) } label: {
                  PhoneRow(title: holding.name, detail: hidden ? nil : WorkbenchFormat.number(holding.shares),
                    symbol: "chart.bar.xaxis", value: WorkbenchFormat.money(holding.value, holding.currency), next: true)
                }.buttonStyle(.plain).accessibilityIdentifier("phone.group.holding")
              }
            }
          }
        }
      case .failure(let error):
        DataWarnings(title: L10n.text("Could not value the account group"), messages: [error.localizedDescription])
      case nil:
        PhoneSection(L10n.text("Group Performance")) {
          PhoneCard {
            PhoneRow(title: L10n.text("Group assets"), detail: WorkbenchFormat.dayLabel(query.options.date),
              isValueLoading: true)
            PhoneRow(title: L10n.text("Accounts"), isValueLoading: true)
            PhoneRow(title: L10n.text("Securities"), isValueLoading: true)
            PhoneRow(title: L10n.text("Time-Weighted Rate of Return"), detail: L10n.text("IRR"),
              isValueLoading: true)
            chartPicker
            ChartLoadingPlaceholder(height: 225, legendItems: showsReturn ? 0 : 2).padding(13)
          }
        }
        PhoneSection(L10n.text("Group Holdings")) {
          PhoneCard { PhoneLoadingRows(count: 4, rowHeight: 58, loadingLabel: L10n.text("Calculating holdings")) }
        }
      }
    }.task(id: query) {
      guard !model.isPreview else { return }
      let document = model.document
      let group = group
      do {
        let overview = try await calculateReport { try calculateGroupOverview(document, group: group, options: query.options) }
        guard !Task.isCancelled else { return }
        result = .success(overview)
      } catch {
        guard !Task.isCancelled else { return }
        result = .failure(error)
      }
      completed = query
    }
  }

  private var chartPicker: some View {
    Picker(L10n.text("Chart"), selection: $showsReturn) {
      Text(L10n.text("Portfolio Value")).tag(false)
      Text(L10n.text("Return")).tag(true)
    }.pickerStyle(.segmented).controlSize(.small).phoneControlRow()
      .accessibilityIdentifier("phone.group.chart-metric")
  }

  private func members(overview: Overview?, pending: Bool) -> some View {
    let accounts = model.document.accounts.filter { group.accountIds.contains($0.id) }
    let portfolios = visibility.portfolios(in: model.document).filter { group.portfolioIds.contains($0.id) }
    let balances = Dictionary((overview?.balances ?? []).map { ($0.accountId, $0.balance) },
      uniquingKeysWith: { first, _ in first })
    let positions = Dictionary(grouping: visibility.visibleHoldings(overview?.holdings ?? [], in: model.document),
      by: \.portfolioId)
    return PhoneSection(L10n.text("Members")) {
      if accounts.isEmpty && portfolios.isEmpty {
        PhoneEmpty(title: L10n.text("No visible members"), symbol: "rectangle.3.group")
      } else {
        PhoneCard {
          ForEach(accounts) { account in
            Button { push(.account(account.id)) } label: {
              PhoneRow(title: account.name,
                detail: WorkbenchFormat.percent(Double(group.accountWeight(account.id)) / 100),
                symbol: "building.columns",
                value: WorkbenchFormat.money(balances[account.id], account.currency), next: true, isValueLoading: pending)
            }.buttonStyle(.plain)
          }
          ForEach(portfolios) { portfolio in
            Button { push(.portfolio(portfolio.id)) } label: {
              PhoneRow(title: assetStatusLabel(portfolio.name, retired: portfolio.retired),
                detail: WorkbenchFormat.percent(Double(group.portfolioWeight(portfolio.id)) / 100),
                symbol: "briefcase",
                value: overview == nil ? "—" : L10n.text("Open positions: %@", String(positions[portfolio.id]?.count ?? 0)),
                sensitive: false, next: true, isValueLoading: pending)
            }.buttonStyle(.plain)
          }
        }
      }
    }
  }
}

struct PhoneSecurityPositions: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let securityID: String
  let push: (PhoneRoute) -> Void
  @State private var completed: Query?
  @State private var result: Result<SecurityLedgerPositions, Error>?

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let id: String
    let date: String
    let costMethod: String
  }

  var body: some View {
    let query = Query(stamp: model.stamp, id: securityID, date: model.options.date, costMethod: model.costMethod)
    let evaluation: Result<SecurityLedgerPositions, Error>? = previewsReportLoading ? nil
      : model.isPreview ? Result { try Self.positions(query, in: model.document) }
      : completed == query ? result : nil
    PhoneSection(L10n.text("Holdings by Portfolio")) {
      switch evaluation {
      case .success(let positions):
        let ids = visibility.visiblePortfolioIDs(in: model.document)
        let holdings = positions.holdings.filter { $0.portfolioId.map(ids.contains) ?? true }
        if holdings.isEmpty {
          PhoneEmpty(title: L10n.text("No visible holdings"), symbol: "briefcase")
        } else {
          PhoneCard {
            ForEach(holdings, id: \.portfolioId) { holding in
              holdingRow(holding, positions: positions)
              if holding.portfolioId != holdings.last?.portfolioId { Divider().padding(.leading, 54) }
            }
          }
        }
        DataWarnings(title: L10n.text("Valuation Notes"), messages: holdings.flatMap(\.warnings))
      case .failure(let error):
        DataWarnings(title: L10n.text("Could not calculate holdings"), messages: [error.localizedDescription])
      case nil:
        PhoneCard {
          PhoneLoadingRows(count: 4, rowHeight: 58, loadingLabel: L10n.text("Calculating holdings"))
        }
      }
    }
    .task(id: query) {
      guard !model.isPreview else { return }
      let document = model.document
      do {
        let positions = try await calculateReport { try Self.positions(query, in: document) }
        guard !Task.isCancelled else { return }
        result = .success(positions)
      } catch {
        guard !Task.isCancelled else { return }
        result = .failure(error)
      }
      completed = query
    }
  }

  private nonisolated static func positions(_ query: Query, in document: PortfolioDocument) throws -> SecurityLedgerPositions {
    try securityLedgerPositions(query.id, document: document, date: query.date, costMethod: query.costMethod)
  }

  private func holdingRow(_ holding: Holding, positions: SecurityLedgerPositions) -> some View {
    let portfolio = model.document.portfolios.first { $0.id == holding.portfolioId }
    let title = portfolio.map { assetStatusLabel($0.name, retired: $0.retired) } ?? L10n.text("Portfolio")
    let detail = hidden ? L10n.text("Value hidden") :
      [L10n.text("%@ shares", WorkbenchFormat.number(holding.shares)),
        WorkbenchFormat.money(holding.value, holding.currency)].joined(separator: " · ")
    return DisclosureGroup {
      PhoneRow(title: L10n.text("Cost Basis"), value: WorkbenchFormat.money(holding.costBasis, holding.currency))
      if holding.currency != positions.reportCurrency {
        PhoneRow(title: L10n.text("Cost basis in %@ (historical)", positions.reportCurrency),
          value: positions.historicalCostText(holding))
      }
      PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(holding.gain, holding.currency))
      PhoneRow(title: L10n.text("Gain (%)"), value: WorkbenchFormat.percent(holding.gainPercent, signed: true))
      if let portfolio {
        PhoneRowLink(title: L10n.text("Open portfolio"), symbol: "briefcase") { push(.portfolio(portfolio.id)) }
      }
    } label: {
      PhoneRow(title: title, detail: detail, symbol: "briefcase")
    }.padding(.trailing, 13)
  }
}
