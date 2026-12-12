#if DEBUG
import AnalysisState
import AppContracts
import AppPresentation
import AppSession
import Foundation
import PortfolioCore
import PortfolioIO

/// The gallery and simulator use the same screens and public synthetic data.
@MainActor enum PhonePreviewScenes {
  static let extraScenes = [
    "overview-report-settings", "ledger-report-settings", "overview-holdings", "watchlist-all", "security-plan-new",
    "launch", "documents", "create", "menu", "menu-dark", "search", "onboarding", "report-settings", "report-settings-dark", "history", "api-keys", "pp-account",
    "settings-language", "settings-privacy", "settings-portfolio-saving", "market-data", "quote-refresh", "index-currency-repair", "payments-chart-controls", "allocation-scope",
    "transactions-date-filter", "transactions-dark", "dashboard-chart-settings", "currency-converter",
    "performance-chart-controls", "performance-chart-controls-dark", "allocation-classifications", "allocation-classifications-dark",
    "risk-return-dark",
    "allocation-classifications-unassigned", "classification-editor-main",
    "dashboards-glass", "dashboards-glass-dark", "trades-controls", "trades-controls-dark", "trades-filters",
    "allocation-scope-picker", "allocation-market-values-dark", "payments-chart-controls-dark",
    "overview-loading", "portfolio-updating", "allocation-loading",
    "securities-holdings-loading", "securities-directory-loading", "security-detail-loading",
    "accounts-loading", "account-detail-loading", "portfolio-detail-loading", "group-detail-loading",
    "performance-contributions-loading", "performance-income-loading", "performance-securities-loading",
    "payments-chart-loading", "payments-matrix-loading", "trades-loading", "currency-history-loading",
    "securities-holdings", "security-selection", "security-detail", "security-detail-long-name", "security-market", "quote-history", "quote-editor", "security-events", "security-note", "stock-split", "account-detail", "portfolio-detail", "group-detail", "watchlist-detail", "plan-detail",
    "booking-detail", "booking-trade-detail", "booking-copy", "booking-edit", "booking-new", "booking-new-dark",
    "booking-deposit-long-name", "booking-deposit-long-name-dark", "booking-buy-long-owner", "booking-buy-long-security",
    "security-edit", "security-edit-manual-quotes", "security-edit-paused", "security-edit-paused-dark",
    "security-edit-paused-privacy", "security-edit-resumed", "security-new", "account-edit", "portfolio-edit",
    "account-detail-privacy", "account-booking-new", "portfolio-booking-new", "ledger-portfolio-new",
    "group-edit", "watchlist-edit", "plan-edit", "pdf-destinations", "csv-destinations", "flex-destinations",
    "holdings-destinations", "securities-destinations", "quotes-destinations",
    "pdf-preview", "csv-preview", "holdings-preview", "securities-preview", "quotes-preview",
    "xml-confirm", "backup-restore", "overview-dark", "overview-privacy", "overview-ytd", "overview-custom", "overview-ranked-holdings", "holdings", "holding-detail", "dashboard-editor", "chart-profiles", "benchmark", "risk-return", "performance-contributions", "performance-income", "performance-securities", "payments-matrix", "trade-detail", "classification-editor", "rebalancing", "plan-run", "plan-book-month"
  ]
  static var ids: [String] { AppSection.allCases.map(\.rawValue) + extraScenes }

  static func make(_ id: String, fixture: URL, directory: URL) throws -> (PhoneModel, PhoneRoute, PhoneImportKind) {
    let model = PhoneModel(directory: directory, sampleURL: fixture, preview: true,
      showsPreviewHoldings: ["securities-holdings", "securities-holdings-loading"].contains(id),
      showsPreviewSecuritySelection: id == "security-selection")
    if id == "launch" { return (model, .documents, .backup) }
    model.openSample()
    guard model.isReady, model.error == nil, let account = model.document.accounts.first,
      let portfolio = model.document.portfolios.first, let security = model.document.securities.first,
      let firstBooking = model.document.transactions.first,
      let buy = model.document.transactions.first(where: { $0.type == "BUY" && $0.ownerType == "portfolio" })
    else { throw ViewInputError(model.error ?? "The public synthetic example could not be opened.") }

    let group = PortfolioGroup(id: "preview-group", name: L10n.text("Long-term portfolio"),
      portfolioIds: [portfolio.id], accountIds: [account.id], accountWeights: [account.id: 8_000])
    let watchlist = Watchlist(id: "preview-watchlist", name: L10n.text("Core positions"), securityIds: [security.id])
    let plan = id == "plan-book-month"
      ? InvestmentPlan(id: "preview-plan", name: L10n.text("Monthly investment"), accountId: account.id,
          start: "2025-02-03", amount: "100", type: "DEPOSIT")
      : InvestmentPlan(id: "preview-plan", name: L10n.text("Monthly investment"), securityId: security.id,
          portfolioId: portfolio.id, accountId: account.id, start: "2025-02-03", amount: "100")
    try enrich(model, group: group, watchlist: watchlist, plan: plan, security: security)

    var kind: PhoneImportKind = .pdf
    let route: PhoneRoute
    if let section = AppSection(rawValue: id) { route = section == .overview ? .home : .section(section) }
    else {
      switch id {
      case "overview-loading", "portfolio-updating": route = .home
      case "allocation-loading": route = .section(.allocation)
      case "documents": route = .documents
      case "create": route = .create
      case "menu", "menu-dark": route = .menu
      case "search": route = .search
      case "onboarding": route = .onboarding
      case "overview-report-settings": route = .overviewReportSettings
      case "ledger-report-settings": route = .ledgerReportSettings
      case "overview-holdings": route = .overviewHoldings
      case "watchlist-all": route = .watchlistAll
      case "security-plan-new": route = .newSecurityPlan(security.id)
      case "report-settings":
        model.period = .yearToDate
        route = .settingsReportSettings
      case "report-settings-dark":
        model.period = .yearToDate
        route = .reportSettings
      case "history": route = .history
      case "settings-language", "settings-privacy", "settings-portfolio-saving": route = .section(.settings)
      case "api-keys": route = .apiKeys
      case "pp-account": route = .ppAccount
      case "security-edit-paused", "security-edit-paused-dark", "security-edit-paused-privacy", "security-edit-resumed":
        var manual = Security(id: "00000000-0000-4000-8000-000000000004", name: "OpenAI",
          currency: "USD", feed: "MANUAL", latestFeed: "MANUAL")
        manual.skipsQuoteUpdates = id != "security-edit-resumed"
        _ = model.session.updateDocument("Preview manual quote sources", statusMessage: nil) { document in
          document.securities.append(manual)
        }
        model.hidden = id.hasSuffix("-privacy")
        route = .editEntity(.security, manual.id)
      case "market-data", "security-edit-manual-quotes":
        _ = model.session.updateDocument("Preview manual quote updates", statusMessage: nil) { document in
          document.securities[0].skipsQuoteUpdates = true
        }
        route = id == "market-data" ? .marketData : .editEntity(.security, security.id)
      case "quote-refresh": route = .quoteRefresh
      case "index-currency-repair":
        let id = "preview-yahoo-index"
        _ = model.session.updateDocument("Preview index currency correction", statusMessage: nil) { document in
          var index = Security(id: id, name: "Synthetic Yahoo index", currency: "EUR")
          index.ticker = "^GSPC"
          index.feed = "YAHOO"
          index.prices = [Price(date: "2025-06-27", value: "120")]
          document.securities.append(index)
        }
        route = .indexCurrencyRepair(id)
      case "test-securities-directory":
        let prices = (1...8).flatMap { month in
          (1...28).map { day in Price(date: String(format: "2024-%02d-%02d", month, day), value: "95") }
        }
        _ = model.session.updateDocument("Populate synthetic directory") { document in
          for number in 1...320 {
            var item = Security(id: "test-directory-\(number)", name: "Synthetic security \(number)", currency: "EUR")
            item.ticker = "EX\(number)"
            item.prices = prices
            document.securities.append(item)
          }
        }
        route = .home
      case "securities-holdings", "securities-holdings-loading", "securities-directory-loading":
        route = .section(.securities)
      case "security-selection":
        _ = model.session.updateDocument("Prepare sample security selection") { document in
          document.securities[0].feed = "YAHOO"
          document.securities[0].ticker = "TESTX"
          document.securities += [
            Security(id: "preview-selection-second", name: "Example Bond Fund", currency: "EUR"),
            Security(id: "preview-selection-third", name: "Example World Fund", currency: "EUR"),
          ]
        }
        route = .section(.securities)
      case "security-detail", "security-detail-loading": route = .security(security.id)
      // Exercise the inline headline with a name wider than the navigation viewport.
      case "security-detail-long-name":
        _ = model.session.updateDocument("Preview long security name") { document in
          document.securities[0].name = "Berkshire Hathaway Inc. Class B — Synthetic Example"
        }
        route = .security(security.id)
      case "security-market":
        _ = model.session.updateDocument("Preview provider configuration", statusMessage: nil) { document in
          document.securities[0].ticker = "TESTX"
          document.securities[0].isin = "DE000SYNTH01"
          document.securities[0].feed = "YAHOO"
        }
        route = .security(security.id)
      case "quote-history": route = .quoteHistory(security.id)
      case "quote-editor": route = .quoteEditor(security.id, .history, security.prices.first?.date)
      case "security-events":
        _ = model.session.updateDocument("Preview events", statusMessage: nil) { document in
          document.securities[0].events = [
            SecurityEvent(date: "2025-03-03", type: "NOTE", details: L10n.text("Portfolio review")),
            SecurityEvent(date: "2025-05-28", type: "DIVIDEND_PAYMENT", paymentDate: "2025-06-02",
              amount: "0.85", currency: security.currency)
          ]
        }
        route = .securityEvents(security.id)
      case "security-note": route = .securityNote(security.id, nil)
      case "stock-split": route = .stockSplit(security.id)
      case "accounts-loading": route = .section(.accounts)
      case "account-detail", "account-detail-loading": route = .account(account.id)
      case "account-detail-privacy": model.hidden = true; route = .account(account.id)
      case "account-booking-new": route = .newLedgerBooking(.account(account.id))
      case "portfolio-booking-new": route = .newLedgerBooking(.portfolio(portfolio.id))
      case "booking-deposit-long-name", "booking-deposit-long-name-dark", "test-booking-account-line-break":
        _ = model.session.updateDocument("Prepare long booking owner") { document in
          document.accounts[0].name = id == "test-booking-account-line-break"
            ? "A\nB" : "Synthetic reserve account for long-name testing"
        }
        route = .newContextBooking(BookingContext(owner: .account(account.id), type: "DEPOSIT"))
      case "booking-buy-long-owner":
        _ = model.session.updateDocument("Prepare long booking destinations") { document in
          document.accounts[0].name = "Synthetic settlement account for long-name testing"
          document.portfolios[0].name = "Synthetic retirement portfolio for long-name testing"
          document.portfolios[0].referenceAccountId = nil
        }
        route = .newContextBooking(BookingContext(owner: .portfolio(portfolio.id), type: "BUY"))
      case "booking-buy-long-security":
        _ = model.session.updateDocument("Prepare long booking selections") { document in
          document.accounts[0].name = "Synthetic settlement account for long-name testing"
          document.portfolios[0].name = "Synthetic retirement portfolio for long-name testing"
          document.securities[0].name = "Synthetic global equity fund for long-name testing"
        }
        route = .newContextBooking(BookingContext(owner: .portfolio(portfolio.id), type: "BUY",
          securityId: security.id))
      case "ledger-portfolio-new": route = .editEntity(.portfolio, nil)
      case "portfolio-detail", "portfolio-detail-loading": route = .portfolio(portfolio.id)
      case "group-detail", "group-detail-loading": route = .group(group.id)
      case "watchlist-detail": route = .watchlist(watchlist.id)
      case "plan-detail", "plan-book-month": route = .plan(plan.id)
      case "booking-trade-detail": route = .booking(buy.id)
      case "booking-detail": route = .booking(firstBooking.id)
      case "booking-copy":
        guard let source = model.document.transactions.first(where: { BookingCopyDraft.supports($0, in: model.document) }),
          let copy = BookingCopyDraft(sourceId: source.id, document: model.document, stamp: model.stamp)
        else { throw ViewInputError("The synthetic booking cannot be duplicated.") }
        route = .copyBooking(PhoneBookingCopy(draft: copy))
      case "booking-edit": route = .editBooking(buy.id)
      case "booking-new", "booking-new-dark": route = .editBooking(nil)
      case "security-edit": route = .editEntity(.security, security.id)
      case "security-new": route = .editEntity(.security, nil)
      case "account-edit": route = .editEntity(.account, account.id)
      case "portfolio-edit": route = .editEntity(.portfolio, portfolio.id)
      case "group-edit": route = .editEntity(.group, group.id)
      case "watchlist-edit":
        guard model.session.updateDocument("Prepare watchlist editor", statusMessage: nil, { document in
          // The public sample supplies the first of 40 unassigned securities.
          document.securities.append(Security(id: "gamma", name: "Gamma", currency: "EUR"))
          document.securities += (1...38).map { Security(id: "fund-\($0)", name: "Fund \($0)", currency: "EUR") }
          let active = ["Alpha", "Beta"].map { Security(id: $0.lowercased(), name: $0, currency: "EUR") }
          let archived = (1...10).map {
            Security(id: "archived-\($0)", name: "Archived Fund \($0)", currency: "EUR", retired: true)
          }
          let members = active + archived
          document.securities += members
          document.watchlists = [Watchlist(id: watchlist.id, name: "Aktien", securityIds: members.map(\.id))]
        }) else { throw ViewInputError(model.error ?? "Could not prepare the watchlist.") }
        route = .editEntity(.watchlist, watchlist.id)
      case "plan-edit": route = .editEntity(.plan, plan.id)
      case "pdf-destinations": route = .importSetup
      case "csv-destinations": route = .importSetup; kind = .csv
      case "flex-destinations": route = .importSetup; kind = .flex
      case "holdings-destinations": route = .importSetup; kind = .positions
      case "securities-destinations": route = .importSetup; kind = .securities
      case "quotes-destinations": route = .importSetup; kind = .quotes
      case "holdings-preview":
        let preview = parsePositionCSV("""
          Wertpapiername;Stück;Wert;Währung;Kursdatum
          Preview fund;5;520;EUR;2025-06-30
          """, document: model.document, account: account, portfolio: portfolio)
        model.importReview = PhoneImportReview(expected: model.stamp, filename: "Holdings-example.csv", source: .positions(preview))
        route = .review
      case "securities-preview":
        let preview = parseSecurityCSV("""
          Wertpapiername;ISIN;Währung
          Preview fund;IE00B4L5Y983;EUR
          """, document: model.document)
        model.importReview = PhoneImportReview(expected: model.stamp, filename: "Securities-example.csv", source: .securities(preview))
        route = .review
      case "quotes-preview":
        let preview = parsePriceCSV("Datum;Kurs\n2025-06-29;123,95\n2025-06-30;125,125")
        model.importReview = PhoneImportReview(expected: model.stamp, filename: "Quotes-example.csv", source: .quotes(security.id, preview))
        route = .review
      case "pdf-preview", "csv-preview":
        route = .review
        let context = ImportContext(accountId: account.id, portfolioId: portfolio.id,
          existingSecurities: model.document.securities, accountCurrency: account.currency)
        let preview = parseCSV("""
          Datum;Typ;Betrag;Währung;Notiz
          2025-06-27;DEPOSIT;300;EUR;Example deposit
          2025-06-28;FEES;1,20;EUR;Example fee
          """, context: context)
        if id == "pdf-preview" {
          let publicFixture = fixture.deletingLastPathComponent()
            .appendingPathComponent("cases/pdf/fintechgroupbank-cash/synthetic-cash.txt")
          let bundled = fixture.deletingLastPathComponent().appendingPathComponent("synthetic-cash.txt")
          let statement = try String(contentsOf: FileManager.default.fileExists(atPath: bundled.path) ? bundled : publicFixture,
                                     encoding: .utf8)
          let batch = parsePDFBatch([PDFImportInput(id: "preview-pdf", filename: "Statement-example.pdf", text: statement)],
                                   context: context)
          model.importReview = PhoneImportReview(expected: model.stamp, filename: "Statement-example.pdf", source: .batch(batch))
        } else {
          model.importReview = PhoneImportReview(expected: model.stamp, filename: "Transactions-example.csv", source: .single(preview))
        }
      case "xml-confirm": model.receiveXML(fixture); route = .confirmXML
      case "backup-restore": route = .confirmBackup
      case "overview-privacy": model.hidden = true; route = .home
      case "overview-dark": route = .home
      case "overview-ranked-holdings":
        guard model.session.updateDocument("Prepare ranked holdings", statusMessage: nil, { document in
          for (id, name, currency, value) in [
            ("preview-eur-position", "Euro position", "EUR", "900"),
            ("preview-usd-position", "US position", "USD", "1050"),
          ] {
            document.securities.append(Security(id: id, name: name, currency: currency,
              prices: [Price(date: "2025-06-30", value: value)]))
            document.transactions.append(Transaction(id: id + "-delivery", ownerType: "portfolio",
              ownerId: portfolio.id, type: "DELIVERY_INBOUND", date: "2025-06-30", amount: value,
              currency: currency, shares: "1", securityId: id))
          }
        }) else { throw ViewInputError(model.error ?? "Could not prepare ranked holdings.") }
        route = .home
      case "overview-ytd": model.period = .yearToDate; route = .home
      case "overview-custom":
        model.valuationDate = WorkbenchFormat.day("2025-06-30")!
        model.customStartDate = WorkbenchFormat.day("2025-01-01")!
        model.period = .custom
        route = .home
      case "holdings": route = .holdings
      case "holding-detail":
        guard let holding = model.overview?.holdings.first
        else { throw ViewInputError("The synthetic portfolio has no holdings.") }
        route = .holding(PhoneHoldingKey(holding))
      case "dashboard-editor": route = .dashboardEditor("preview-dashboard")
      case "dashboards-glass", "dashboards-glass-dark":
        model.valuationDate = WorkbenchFormat.day("2025-06-30")!
        _ = model.session.updateDocument("Preview dashboard report", statusMessage: nil) { document in
          document.dashboards = [Dashboard(id: "preview-dashboard", name: L10n.text("Dashboard"),
            columns: [DashboardColumn(widgets: [
              DashboardWidget(type: DashboardWidgetKind.heading.rawValue, label: L10n.text("Year to date")),
              DashboardWidget(type: DashboardWidgetKind.calculation.rawValue,
                configuration: ["REPORTING_PERIOD": "F2024-12-31_2025-06-30"])
            ])])]
        }
        route = .section(.dashboards)
      case "dashboard-chart-settings":
        _ = model.session.updateDocument("Preview dashboard chart settings", statusMessage: nil) {
          $0.chartProfiles = [ChartProfileDraft.create(.assets,
            name: L10n.text("Portfolio review"), id: "preview-dashboard-chart-profile")]
        }
        route = .dashboardEditor("preview-dashboard", initialWidget: DashboardPosition(column: 0, widget: 1))
      case "transactions-date-filter":
        let from = WorkbenchFormat.day("2025-01-01")!
        let until = WorkbenchFormat.day("2025-06-30")!
        route = .journal(.owner(.account(account.id)), initialDateRange: from...until)
      case "transactions-dark": route = .section(.transactions)
      case "currency-converter":
        let date = "2026-11-13"
        _ = model.session.updateDocument("Preview currency converter", statusMessage: nil) {
          $0.exchangeRates = [ExchangeRate(date: date, baseCurrency: "EUR", currency: "USD", rate: "1.1165")]
        }
        route = .currencyConverter(WorkbenchFormat.day(date)!)
      case "chart-profiles", "performance-chart-controls", "performance-chart-controls-dark":
        let document = model.document
        var comparison = ChartProfileDraft.create(
          .performance, name: "Benchmark", id: "preview-chart-profile")
        for security in document.securities.filter({ !$0.prices.isEmpty }).prefix(2) {
          try ChartProfileDraft.add("[b]Security" + security.id, to: &comparison, in: document)
        }
        _ = model.session.updateDocument("Preview chart profile", statusMessage: nil) {
          $0.chartProfiles = [comparison,
            ChartProfileDraft.create(.assets, name: L10n.text("Portfolio review"),
              id: "preview-asset-profile")]
        }
        model.valuationDate = WorkbenchFormat.day("2025-06-30")!
        model.period = .yearToDate
        route = id == "chart-profiles" ? .chartProfiles(.performance) : .section(.performance)
      case "benchmark": route = .benchmark
      case "risk-return", "risk-return-dark": route = .riskReturn
      case "performance-contributions", "performance-contributions-loading": route = .performanceBreakdown(.contributions)
      case "performance-income", "performance-income-loading": route = .performanceBreakdown(.income)
      case "performance-securities", "performance-securities-loading": route = .performanceBreakdown(.securities)
      case "trades-loading": route = .section(.trades)
      case "trades-controls", "trades-controls-dark", "trades-filters":
        model.valuationDate = WorkbenchFormat.day("2025-06-30")!
        model.period = .yearToDate
        route = .section(.trades)
      case "currency-history-loading": route = .section(.currencies)
      case "payments-matrix", "payments-matrix-loading": route = .paymentsMatrix
      case "payments-chart-controls", "payments-chart-controls-dark", "payments-chart-loading":
        model.valuationDate = WorkbenchFormat.day("2025-12-31")!
        model.period = .yearToDate
        route = .section(.payments)
      case "allocation-scope":
        model.reportScopeSelection = .account(account.id)
        route = .section(.allocation)
      case "allocation-scope-picker", "allocation-market-values-dark":
        route = .section(.allocation)
      case "allocation-classifications", "allocation-classifications-dark":
        route = .section(.allocation)
      case "trade-detail":
        let trades = try collectClosedTrades(model.document, options: model.options)
        guard let trade = TradeReportRow.rows(trades).first
        else { throw ViewInputError("The synthetic portfolio has no trades.") }
        route = .trade(PhoneTradeSelection(row: trade, stamp: model.stamp))
      case "classification-editor": route = .taxonomyEditor(model.document.taxonomies.first?.id)
      case "classification-editor-main", "allocation-classifications-unassigned":
        guard model.session.updateDocument("Prepare classification screenshot", statusMessage: nil, { document in
          if id == "classification-editor-main" {
            var root = document.taxonomies[0].root.children[0]
            root.children.removeAll()
            root.weight = "10000"
            document.taxonomies[0].root = root
          } else {
            document.taxonomies[0].root.children[0].assignments[0].weight = "9000"
            document.taxonomies[0].root.children[1].assignments.removeAll()
          }
        }) else { throw ViewInputError(model.error ?? "Could not prepare the classification.") }
        route = id == "classification-editor-main" ? .taxonomyEditor(model.document.taxonomies.first?.id) : .section(.allocation)
      case "rebalancing": route = .rebalancing
      case "plan-run": route = .planRun(plan.id)
      default: throw ViewInputError("Unknown phone scene: \(id)")
      }
    }
    return (model, route, kind)
  }

  private static func enrich(_ model: PhoneModel, group: PortfolioGroup, watchlist: Watchlist,
                             plan: InvestmentPlan, security: Security) throws {
    guard model.session.updateDocument("Prepare screenshot example", statusMessage: nil, { document in
      document.portfolioGroups = [group]
      document.watchlists = [watchlist]
      document.plans = [plan]
      document.dashboards = [Dashboard(id: "preview-dashboard", name: L10n.text("Portfolio review"),
        columns: [DashboardColumn(widgets: [
          DashboardWidget(type: DashboardWidgetKind.totalSum.rawValue),
          DashboardWidget(type: DashboardWidgetKind.assetChart.rawValue),
          DashboardWidget(type: DashboardWidgetKind.monthlyReturnHeatmap.rawValue)
        ])])]
      document.taxonomies = [Taxonomy(id: "preview-assets", name: L10n.text("Asset classes"),
        root: Classification(id: "preview-root", name: "Assets", children: [
          Classification(id: "preview-equity", name: "Equity", weight: "7500",
            children: [Classification(id: "preview-subcategory", name: L10n.text("Category"), weight: "0")],
            assignments: [ClassificationAssignment(vehicleId: security.id, weight: "10000")]),
          Classification(id: "preview-cash", name: "Cash", weight: "2500",
            assignments: group.accountIds.map { ClassificationAssignment(vehicleId: $0, weight: "10000") })
        ]))]
      document.exchangeRates = [
        ExchangeRate(date: "2025-06-27", baseCurrency: "EUR", currency: "USD", rate: "1.1704"),
        ExchangeRate(date: "2025-06-30", baseCurrency: "EUR", currency: "USD", rate: "1.1720"),
      ]
      document.securities[0].prices += [
        Price(date: "2025-02-01", value: "107.15"), Price(date: "2025-03-01", value: "112.44"),
        Price(date: "2025-04-01", value: "108.82"), Price(date: "2025-05-01", value: "119.34"),
        Price(date: "2025-06-01", value: "121.83"),
      ]
      document.securities[0].prices.sort { $0.date < $1.date }
    }) else { throw ViewInputError(model.error ?? "Could not prepare the example.") }
  }
}
#endif
