import MarketDataState
import AppKit
import AppContracts
import DesignSystem
import FeatureBookings
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureImports
import FeaturePlanning
import FeatureRealEstate
import FeatureWalkthrough
import PortfolioIO
import PortfolioMarketData
import PortfolioCore
import PortfolioPersistence
import SwiftUI

/// Public-fixture rendering through the same RootView used by the interactive app.
/// This entry point never opens the portfolio catalog or starts background services.
@MainActor enum ScreenshotScenes {
  struct Scene {
    let id: String
    let section: AppSection?
    var showsSecurityPositions: Bool { id == "security-detail" || id == "security-detail-privacy" }

    var size: NSSize {
      if showsSecurityPositions { return NSSize(width: 1360, height: 1100) }
      if id == "estate-design-holdings" { return NSSize(width: 1400, height: 915) }
      if id == "estate-design-holdings-narrow" { return NSSize(width: 1010, height: 1120) }
      if id.hasPrefix("estate-design-journal") { return NSSize(width: 1400, height: 900) }
      if id.hasPrefix("estate-design-") { return NSSize(width: 1400, height: 1120) }
      if id == "overview-wide" { return NSSize(width: 1512, height: 949) }
      if id == "settings-wide" { return NSSize(width: 1760, height: 900) }
      if id == "risk-return" { return NSSize(width: 1360, height: 1100) }
      if id == "accounts-recent-transactions" { return NSSize(width: 1360, height: 1100) }
      if id.hasPrefix("estate-construction-funding") { return NSSize(width: 1512, height: 1660) }
      if id == "estate-overview-classification" { return NSSize(width: 1360, height: 1120) }
      if ["estate-overview", "estate-overview-components"].contains(id) {
        return NSSize(width: 1360, height: 1350)
      }
      if id == "estate-overview-dark" { return NSSize(width: 1080, height: 1350) }
      let narrow = [
        "overview-narrow", "sidebar-overview-narrow", "sidebar-overview-dark",
        "walkthrough-overview-narrow", "sidebar-editing-dark", "sidebar-settings-dark",
        "security-selection-narrow", "journal-inspector-narrow", "settings-narrow", "account-balance-chart-narrow",
        "transactions-date-filter-narrow", "journal-toolbar-narrow",
        "overview-custom-narrow", "overview-table-narrow",
        "dashboard-chart-settings-narrow", "dashboard-editor-library-narrow",
        "performance-chart-controls-dark", "risk-chart-controls-dark", "performance-securities-narrow",
        "trade-inspector-narrow", "plan-inline-narrow", "group-panels-narrow",
        "currency-converter-narrow",
        "import-tasks-narrow", "watchlist-narrow", "watchlist-narrow-dark", "security-chart-narrow", "security-chart-custom-narrow",
      ].contains(id)
      return NSSize(
        width: id == "import-tasks-narrow" ? 820
          : narrow ? 1080 : id == "payments-matrix-narrow" || id == "allocation-comparison-narrow" ? 1060 : 1360,
        height: id == "overview-table-narrow" ? 1150 : narrow ? 700 : id.hasPrefix("allocation-comparison") ? 1300
          : id.hasPrefix("portfolio-positions") ? 1200
          : id.hasPrefix("classification-picker") ? 1100 : 900)
    }
  }

  private static let estateLoadingScenes: [String: String] = {
    let baseScenes = [
      "estate-overview", "estate-holdings", "estate-property", "estate-units", "estate-rental",
      "estate-journal", "estate-financing", "estate-construction-confirmed", "estate-valuations", "estate-cashflow"
    ]
    var variants = Dictionary(uniqueKeysWithValues: baseScenes.map { ($0 + "-loading", $0) })
    variants["estate-holdings-loading-dark"] = "estate-holdings"
    variants["estate-holdings-loading-privacy"] = "estate-holdings"
    variants["estate-sidebar-editing"] = "estate-units"
    variants["estate-sidebar-settings"] = "estate-units"
    variants["estate-overview-sidebar-editing"] = "estate-overview"
    variants["estate-construction-partial"] = "estate-construction-confirmed"
    variants["estate-construction-installments-dark"] = "estate-construction-installments"
    variants["estate-construction-installments-privacy"] = "estate-construction-installments"
    variants["estate-construction-installments-partial"] = "estate-construction-installments"
    variants["estate-construction-funding-privacy"] = "estate-construction-funding"
    variants["estate-construction-funding-dark"] = "estate-construction-funding"
    variants["estate-construction-funding-table"] = "estate-construction-funding"
    variants["estate-construction-funding-table-privacy"] = "estate-construction-funding"
    variants["estate-financing-privacy"] = "estate-financing-complete"
    variants["estate-financing-dark"] = "estate-financing-complete"
    variants["estate-valuations-dark"] = "estate-valuations"
    return variants
  }()

  private static func constructionInstallmentsExample(includePayments: Bool = false,
    firstDrawAmount: String = "107500"
  ) -> RealEstateProperty {
    let acquisition = "2026-09-01"
    let handover = "2027-09-01"
    let bank = RealEstateEntry(kind: .loan, name: L10n.text("Bank loan"), day: acquisition, planned: true,
      values: ["amount": "280000", "rate": "3.6", "monthly": "1484", "fixedYears": "10"])
    let kfw = RealEstateEntry(kind: .loan, name: "KfW 297/298", day: acquisition, planned: true,
      values: ["amount": "150000", "rate": "2.58", "monthly": "552.50", "fixedYears": "10"])
    let milestones = [
      ("Start of earthworks", "2026-10-25", "25"),
      ("Shell and roof complete", "2027-04-01", "28"),
      ("Interior plaster and screed", "2027-05-01", "18.5"),
      ("Window installation", "2027-06-01", "10"),
      ("Rough-in plumbing and electrics", "2027-08-01", "10"),
      ("Completion and handover", handover, "8.5"),
    ].map { name, day, rate in
      RealEstateEntry(kind: .milestone, name: L10n.text(name), day: day, planned: true, values: ["rate": rate])
    }
    let draw = RealEstateEntry(kind: .draw, name: L10n.text("Disbursement"), day: "2026-10-25",
      values: ["amount": firstDrawAmount, "milestoneID": milestones[0].id.uuidString], relatedID: kfw.id)
    let purchase = RealEstateEntry(kind: .acquisition, name: L10n.text("Acquisition"), day: acquisition,
      planned: true, values: ["amount": "430000", "fees": "23650"])
    var entries = [purchase, bank, kfw] + milestones + [draw]
    if includePayments {
      entries.append(.init(kind: .purchasePayment, name: L10n.text("Purchase installment payment"), day: draw.day,
        values: ["amount": "107500", "milestoneID": milestones[0].id.uuidString]))
      for (date, amount) in [("2026-09-30", "53.93"), ("2026-10-30", "231.13")] {
        entries.append(.init(kind: .constructionInterest, name: L10n.text("Construction-period interest"), day: date,
          values: ["amount": amount, "category": "construction"], relatedID: kfw.id))
      }
    }
    return RealEstateProperty(name: L10n.text("Example apartment"), status: .planning,
      entries: entries, constructionCompletionDay: handover)
  }

  static let scenes: [Scene] = {
    // Build each group separately to keep Swift's type checking bounded.
    var scenes: [Scene] = [Scene(id: "launch", section: nil),
      Scene(id: "portfolio-list", section: nil), Scene(id: "portfolio-opening", section: nil)]
    scenes.append(contentsOf: [
      "estate-overview", "estate-overview-privacy", "estate-overview-incomplete", "estate-overview-dark",
      "estate-overview-classification", "estate-overview-components", "estate-overview-fx-history",
      "estate-holdings", "estate-holdings-privacy", "estate-holdings-dark",
      "estate-property", "estate-units",
      "estate-rental", "estate-journal", "estate-financing", "estate-construction", "estate-valuations",
      "estate-financing-complete", "estate-financing-movements", "estate-construction-confirmed",
      "estate-construction-installments", "estate-construction-funding", "estate-installment-payment",
      "estate-cashflow", "estate-rent-editor",
      "estate-workbook-update", "estate-activation", "estate-workbook-actual",
    ].map { Scene(id: $0, section: .overview) })
    scenes.append(contentsOf: estateDesignSections.keys.sorted().map { Scene(id: $0, section: .overview) })
    scenes.append(contentsOf: estateLoadingScenes.keys.sorted().map { Scene(id: $0, section: .overview) })
    scenes.append(contentsOf: WalkthroughStep.allCases.map {
      Scene(id: "walkthrough-" + $0.rawValue, section: nil)
    })
    scenes.append(contentsOf: [Scene(id: "walkthrough-overview-month", section: nil),
       Scene(id: "walkthrough-overview-narrow", section: nil),
       Scene(id: "walkthrough-overview-empty", section: nil),
       Scene(id: "walkthrough-finish-privacy", section: nil),
       Scene(id: "walkthrough-analysis-dark", section: nil)])
    scenes.append(contentsOf: AppSection.allCases.map {
      Scene(id: $0 == .dashboards ? "dashboard" : $0 == .watchlists ? "watchlist" : $0.rawValue, section: $0)
    })
    scenes.append(contentsOf: [
      // Compare native page and metric text styles at standard, narrow, and wide widths.
      "overview-dark", "overview-narrow", "overview-wide", "overview-privacy",
      "sidebar-overview-wide", "sidebar-overview-narrow", "sidebar-overview-dark",
      "transaction-import-sheet",
    ].map { Scene(id: $0, section: .overview) })
    scenes.append(contentsOf: ["plans-table", "sidebar-plans"].map { Scene(id: $0, section: .plans) })
    scenes.append(Scene(id: "overview-custom-narrow", section: .overview))
    scenes.append(Scene(id: "overview-table-narrow", section: .overview))
    scenes.append(Scene(id: "overview-loading", section: .overview))
    scenes.append(Scene(id: "portfolio-updating", section: .overview))
    scenes.append(Scene(id: "performance-chart-controls-loading", section: .performance))
    scenes.append(Scene(id: "performance-chart-controls-dark", section: .performance))
    scenes.append(Scene(id: "performance-chart-controls", section: .performance))
    scenes.append(Scene(id: "performance-income-controls", section: .performance))
    scenes.append(Scene(id: "performance-securities-controls", section: .performance))
    scenes.append(Scene(id: "performance-securities-narrow", section: .performance))
    scenes.append(contentsOf: ["performance-income-loading", "performance-securities-loading"]
      .map { Scene(id: $0, section: .performance) })
    scenes.append(Scene(id: "risk-chart-controls-dark", section: .performance))
    scenes.append(Scene(id: "risk-return", section: .performance))
    scenes.append(Scene(id: "benchmark-chart-controls", section: .performance))
    scenes.append(Scene(id: "payments-chart-controls-dark", section: .payments))
    scenes.append(Scene(id: "payments-chart-loading", section: .payments))
    scenes.append(Scene(id: "allocation-scope", section: .allocation))
    scenes.append(Scene(id: "chart-profiles", section: .performance))
    scenes.append(Scene(id: "chart-profiles-dark", section: .performance))
    scenes.append(contentsOf: ["dashboard-chart-settings", "dashboard-chart-settings-narrow", "dashboard-chart-settings-dark",
      "dashboard-chart-settings-loading", "dashboard-editor-library", "dashboard-editor-library-narrow"]
      .map { Scene(id: $0, section: .dashboards) })
    scenes.append(contentsOf: ["trade-inspector", "trade-inspector-dark", "trade-inspector-narrow",
      "trade-inspector-privacy", "trades-loading"].map { Scene(id: $0, section: .trades) })
    scenes.append(Scene(id: "account-balance-chart", section: .accounts))
    scenes.append(Scene(id: "account-balance-chart-dark", section: .accounts))
    scenes.append(Scene(id: "account-balance-chart-narrow", section: .accounts))
    scenes.append(contentsOf: ["accounts-recent-transactions", "account-balance-chart-privacy",
      "ledger-account-edit", "ledger-booking-new", "ledger-portfolio-new"]
      .map { Scene(id: $0, section: .accounts) })
    scenes.append(contentsOf: ["account-balance-chart-loading", "accounts-loading", "portfolio-detail-loading"]
      .map { Scene(id: $0, section: .accounts) })
    scenes.append(Scene(id: "dashboard-empty", section: .dashboards))
    scenes.append(Scene(id: "account-import", section: .transfer))
    scenes.append(Scene(id: "groups-empty", section: .groups))
    scenes.append(Scene(id: "group-report-loading", section: .groups))
    scenes.append(contentsOf: ["group-panels", "group-panels-narrow", "group-panels-dark"]
      .map { Scene(id: $0, section: .groups) })
    scenes.append(Scene(id: "currency-history-loading", section: .currencies))
    scenes.append(Scene(id: "securities-holdings-loading", section: .securities))
    scenes.append(Scene(id: "security-detail-loading", section: .securities))
    scenes.append(Scene(id: "allocation-market-loading", section: .allocation))
    scenes.append(Scene(id: "sidebar-toolbar-divider", section: .allocation))
    scenes.append(Scene(id: "sidebar-toolbar-divider-dark", section: .allocation))
    scenes.append(Scene(id: "sidebar-toolbar-divider-hidden", section: .allocation))
    scenes.append(contentsOf: ["currency-converter", "currency-converter-dark",
      "currency-converter-narrow", "currency-converter-privacy"].map { Scene(id: $0, section: .currencies) })
    scenes.append(contentsOf: [Scene(id: "security-detail", section: .securities),
       Scene(id: "security-detail-privacy", section: .securities),
       Scene(id: "security-discovery", section: .securities),
       Scene(id: "security-new", section: .securities),
       Scene(id: "security-edit", section: .securities),
       Scene(id: "security-edit-manual-quotes", section: .securities),
       Scene(id: "security-edit-paused", section: .securities),
       Scene(id: "security-edit-paused-dark", section: .securities),
       Scene(id: "security-edit-resumed", section: .securities),
       Scene(id: "security-edit-dark", section: .securities),
       Scene(id: "security-edit-privacy", section: .securities),
       Scene(id: "quote-warnings", section: .overview),
       Scene(id: "data-check", section: .overview),
       Scene(id: "index-currency-repair", section: .securities)])
    scenes.append(contentsOf: ["booking-purchase", "booking-purchase-dark", "booking-purchase-privacy", "booking-sale", "booking-deposit", "transactions-scope"].map {
      Scene(id: $0, section: .transactions)
    })
    scenes.append(contentsOf: ["group-editor", "group-editor-inactive", "group-editor-privacy"].map {
      Scene(id: $0, section: .groups)
    })
    scenes.append(contentsOf: ["allocation-comparison", "allocation-comparison-privacy", "allocation-comparison-dark", "allocation-comparison-loading",
       "allocation-comparison-narrow", "allocation-comparison-open", "allocation-comparison-excessive",
       "allocation-comparison-unassigned"].map {
      Scene(id: $0, section: .allocation)
    })
    scenes.append(contentsOf: ["portfolio-detail", "portfolio-positions", "portfolio-positions-dark", "portfolio-positions-privacy",
       "portfolio-empty"].map { Scene(id: $0, section: .accounts) })
    scenes.append(contentsOf: ["sidebar-personal", "sidebar-editing", "sidebar-manage", "sidebar-editing-dark"].map {
      Scene(id: $0, section: .overview)
    })
    scenes.append(Scene(id: "sidebar-settings-dark", section: .settings))
    scenes.append(Scene(id: "settings-language", section: .settings))
    scenes.append(Scene(id: "settings-privacy", section: .settings))
    scenes.append(Scene(id: "settings-wide", section: .settings))
    scenes.append(Scene(id: "settings-portfolio-saving", section: .settings))
    scenes.append(contentsOf: ["payments-matrix", "payments-matrix-privacy", "payments-matrix-narrow",
      "payments-matrix-short", "payments-matrix-loading"].map {
      Scene(id: $0, section: .payments)
    })
    scenes.append(contentsOf: ["classification-editor", "classification-editor-assignments", "classification-editor-privacy",
       "classification-editor-accounts", "classification-editor-inactive", "classification-editor-all",
       "classification-editor-reorder", "classification-editor-saving", "classification-editor-main"].map {
      Scene(id: $0, section: .allocation)
    })
    scenes.append(contentsOf: ["classification-picker", "classification-picker-dark"].map {
      Scene(id: $0, section: .allocation)
    })
    // The latest quote appears in the read-only summary. The plot uses only
    // historical quotes, including when a newer or same-day quote exists.
    scenes.append(contentsOf: ["security-chart-latest", "security-chart-latest-only", "security-chart-same-date",
       "security-chart-older-latest", "security-chart-history-only", "security-chart-empty",
       "security-chart-dark", "security-chart-privacy", "security-chart-narrow",
       "security-chart-month", "security-chart-quarter", "security-chart-ytd",
       "security-chart-all", "security-chart-custom", "security-chart-custom-narrow"]
      .map { Scene(id: $0, section: .securities) })
    scenes.append(contentsOf: ["security-selection", "security-selection-dark", "security-selection-privacy",
       "security-selection-narrow", "security-selection-multiple"].map { Scene(id: $0, section: .securities) })
    scenes.append(contentsOf: ["journal-inspector", "journal-inspector-privacy", "journal-inspector-narrow",
      "journal-inspector-dark", "journal-inspector-cash"]
      .map { Scene(id: $0, section: .transactions) })
    scenes.append(contentsOf: ["transactions-date-filter", "transactions-date-filter-narrow"]
      .map { Scene(id: $0, section: .transactions) })
    scenes.append(contentsOf: ["journal-toolbar", "journal-toolbar-narrow", "journal-toolbar-dark"]
      .map { Scene(id: $0, section: .transactions) })
    scenes.append(contentsOf: [Scene(id: "readme-overview", section: .overview),
       Scene(id: "readme-dashboard", section: .dashboards),
       Scene(id: "readme-allocation", section: .allocation),
       Scene(id: "readme-payments", section: .payments),
       Scene(id: "readme-security", section: .securities),
       Scene(id: "readme-securities", section: .securities),
       Scene(id: "readme-accounts", section: .accounts),
       Scene(id: "readme-journal", section: .transactions),
       Scene(id: "readme-pdf-import", section: .transfer)])
    scenes.append(contentsOf: [Scene(id: "watchlist-long-names", section: .watchlists),
       Scene(id: "watchlist-edit", section: .watchlists),
       Scene(id: "watchlist-narrow", section: .watchlists),
       Scene(id: "watchlist-narrow-dark", section: .watchlists)])
    scenes.append(contentsOf: [Scene(id: "plan-inline", section: .plans),
       Scene(id: "plan-inline-due-dark", section: .plans),
       Scene(id: "plan-inline-narrow", section: .plans),
       Scene(id: "plan-inline-privacy", section: .plans),
       Scene(id: "plan-inline-book-month", section: .plans),
       Scene(id: "plans-empty", section: .plans),
       Scene(id: "plan-editor-new", section: .plans),
       Scene(id: "plan-editor-edit-dark", section: .plans),
       Scene(id: "plan-editor-privacy", section: .plans),
       Scene(id: "settings-narrow", section: .settings),
       Scene(id: "import-tasks", section: .transfer),
       Scene(id: "import-tasks-narrow", section: .transfer)])
    return scenes
  }()

  private static func sidebarLayout(for id: String) -> SidebarLayout {
    var layout = SidebarLayout.standard
    if id == "sidebar-overview-wide" {
      layout.width = SidebarLayout.maximumWidth
      return layout
    }
    if id.hasPrefix("sidebar-overview-") || id == "sidebar-plans" {
      layout.width = SidebarLayout.minimumWidth
      return layout
    }
    if id.hasPrefix("sidebar-toolbar-divider") {
      layout.width = id.hasSuffix("-dark") ? SidebarLayout.minimumWidth : 278
      return layout
    }
    guard id.hasPrefix("sidebar-") else { return layout }
    layout.groups.insert(
      SidebarLayout.Group(id: "daily", customName: L10n.text("My Daily Work"), entries: []), at: 0)
    for section in [AppSection.overview, .accounts, .transactions] {
      layout.move(.section(section), to: "daily")
    }
    layout.toggleVisibility(.section(.trades))
    layout.toggleVisibility(.section(.payments))
    layout.collapsed = ["analysis", "transactions", "administration"]
    layout.width = id.hasSuffix("-dark") ? SidebarLayout.minimumWidth : 278
    return layout
  }

  static func runIfRequested() -> Bool {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments == ["--list-screenshot-scenes"] {
      print(String(data: try! JSONSerialization.data(withJSONObject: scenes.map(\.id)), encoding: .utf8)!)
      return true
    }
    guard arguments.contains("--screenshot-scene") else { return false }
    do {
      guard arguments.count == 8 else { throw CaptureError.invalidArguments }
      var options: [String: String] = [:]
      for index in stride(from: 0, to: arguments.count, by: 2) {
        guard options[arguments[index]] == nil else { throw CaptureError.invalidArguments }
        options[arguments[index]] = arguments[index + 1]
      }
      guard let scene = scenes.first(where: { $0.id == options["--screenshot-scene"] }),
        let language = options["--language"], ["de", "en"].contains(language),
        let databasePath = options["--database"], let outputPath = options["--output"],
        Set(options.keys) == ["--screenshot-scene", "--language", "--database", "--output"]
      else { throw CaptureError.invalidArguments }

      let estateID = estateLoadingScenes[scene.id] ?? scene.id
      // Use a volatile argument domain: screenshot launches must not change user preferences.
      UserDefaults.standard.setVolatileDomain([
        "interfaceLanguage": language, "AppleLanguages": [language],
        "AppleLocale": language == "de" ? "de_DE" : "en_GB",
        "hidesFinancialValues": false, "showsInactiveAssets": false, "costMethod": "fifo",
        "bookingCSVPresetsV1": Data(),
      ], forName: UserDefaults.argumentDomain)
      NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
      let app = NSApplication.shared
      app.setActivationPolicy(.accessory)
      app.appearance = NSAppearance(named: scene.id.hasSuffix("-dark") ? .darkAqua : .aqua)
      NSAnimationContext.current.duration = 0
      let database = URL(fileURLWithPath: databasePath)
      let store = try PortfolioStore.createNew(database)
      let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(scene.id.hasPrefix("readme-")
          ? ".local/screenshots/Cockpit-Demo.xml" : "src/reference/fixtures/synthetic.xml")
      var document = try parsePortfolioXML(String(contentsOf: fixture, encoding: .utf8))
      if scene.section == .currencies {
        // Exercise the full-width chart and history table with invented rates.
        document.exchangeRates = [
          ExchangeRate(date: "2025-01-03", baseCurrency: "EUR", currency: "USD", rate: "1.08"),
          ExchangeRate(date: "2025-04-01", baseCurrency: "EUR", currency: "USD", rate: "1.11"),
          ExchangeRate(date: "2025-08-01", baseCurrency: "EUR", currency: "USD", rate: "1.09"),
          ExchangeRate(date: "2025-12-30", baseCurrency: "EUR", currency: "USD", rate: "1.15"),
        ]
        if scene.id.hasPrefix("currency-converter") {
          document.exchangeRates?.append(
            ExchangeRate(date: "2026-11-13", baseCurrency: "EUR", currency: "USD", rate: "1.1165"))
        }
      }
      if scene.id.hasPrefix("plan-inline"), let account = document.accounts.first {
        document.plans = [InvestmentPlan(
          id: "screenshot-inline-plan", name: "Cockpit Example Savings",
          accountId: account.id, start: "2025-01-01", amount: "100", type: "DEPOSIT")]
      }
      if scene.id == "plans-table", let account = document.accounts.first {
        document.plans = (1...14).map { index in
          InvestmentPlan(
            id: "screenshot-plan-\(index)", name: "Example plan \(index)", accountId: account.id,
            start: "2025-01-15", interval: index.isMultiple(of: 2) ? 1 : 3,
            amount: "\(index * 50).00", type: "DEPOSIT")
        }
      }
      if scene.id == "plans-empty" { document.plans = [] }
      if scene.id == "plan-editor-edit-dark", let account = document.accounts.first,
        let portfolio = document.portfolios.first, let security = document.securities.first
      {
        document.plans = [InvestmentPlan(
          id: "screenshot-purchase-plan", name: "Cockpit Example Savings",
          securityId: security.id, portfolioId: portfolio.id, accountId: account.id,
          start: "2025-02-01", amount: "250", type: "PURCHASE_OR_DELIVERY")]
      }
      var journalSelection: String?
      if scene.id == "journal-inspector-cash" {
        journalSelection = document.transactions.first { $0.type == "DEPOSIT" }?.id
      } else if scene.id.hasPrefix("journal-inspector"),
        let purchase = document.transactions.firstIndex(where: {
          $0.ownerType == "portfolio" && $0.type == "BUY"
        }),
        let settlement = document.transactions.firstIndex(where: {
          $0.ownerType == "account" && $0.type == "BUY"
        })
      {
        let link = "screenshot-journal-purchase"
        document.transactions[purchase].crossEntryId = link
        document.transactions[settlement].crossEntryId = link
        journalSelection = document.transactions[purchase].id
      }
      if scene.id.hasPrefix("booking-") {
        // Archived entries precede active ones to exercise transaction-entry defaults.
        document.accounts.insert(
          Account(id: "screenshot-archived-booking-cash", name: "Archived cash", currency: "EUR", retired: true),
          at: 0)
        document.portfolios.insert(
          Portfolio(id: "screenshot-archived-booking-portfolio", name: "Archived investments",
            referenceAccountId: "screenshot-archived-booking-cash", retired: true), at: 0)
      }
      if scene.id.hasPrefix("payments-matrix"), let original = document.securities.first,
        let dividend = document.transactions.first(where: { $0.type == "DIVIDENDS" })
      {
        // Invented public-fixture rows exercise stripes, long names and the last row's visibility.
        for index in 2...6 {
          var security = original
          security.id = "screenshot-payment-asset-\(index)"
          security.name = index == 2
            ? "Cockpit Example International Equity UCITS ETF (Acc)"
            : "Cockpit Example Asset \(index)"
          document.securities.append(security)
          var payment = dividend
          payment.id = "screenshot-dividend-\(index)"
          payment.securityId = security.id
          payment.amount = "\(index).25"
          document.transactions.append(payment)
        }
        var interest = dividend
        interest.id = "screenshot-interest"
        interest.type = "INTEREST"
        interest.securityId = nil
        interest.amount = "1.23"
        document.transactions.append(interest)
      }
      if scene.id.hasPrefix("portfolio-") || scene.id == "overview-table-narrow",
        let original = document.securities.first,
        let portfolio = document.portfolios.first
      {
        let count = scene.id == "portfolio-empty" ? 0 : scene.id == "portfolio-detail" ? 2 : 23
        document.transactions.removeAll { $0.ownerType == "portfolio" || $0.securityId != nil }
        document.securities = []
        for index in 0..<count {
          var security = original
          security.id = "screenshot-position-\(index)"
          security.name = "Cockpit Example Fund " + String(format: "%02d", index + 1)
          security.ticker = "EX\(index + 1)"
          document.securities.append(security)
          document.transactions.append(Transaction(
            id: "screenshot-position-buy-\(index)", ownerType: "portfolio", ownerId: portfolio.id,
            type: "DELIVERY_INBOUND", date: "2025-01-02", amount: "1000", currency: "EUR",
            shares: "10", securityId: security.id))
        }
      }
      if scene.id == "readme-dashboard" {
        document.dashboards = [Dashboard(id: "readme-dashboard", name: L10n.text("Overview"), columns: [
          DashboardColumn(widgets: [newDashboardWidget(.totalSum), newDashboardWidget(.assetChart),
            newDashboardWidget(.earnings)]),
          DashboardColumn(widgets: [newDashboardWidget(.ttwr), newDashboardWidget(.returnChart),
            newDashboardWidget(.topContributors)]),
        ])]
      }
      if scene.id.hasPrefix("performance-chart-controls") {
        document.chartProfiles = [ChartProfileDraft.create(
          .performance, name: "Benchmark", id: "screenshot-performance-profile")]
      }
      if scene.id == "performance-securities-narrow", !document.securities.isEmpty {
        document.securities[0].name = "Cockpit Example Global Equity UCITS ETF USD Accumulating"
        document.securities[0].ticker = "EXEQ"
      }
      if scene.id.hasPrefix("chart-profiles") {
        var comparison = ChartProfileDraft.create(
          .performance, name: "Benchmark", id: "screenshot-chart-profile")
        for security in document.securities.filter({ !$0.prices.isEmpty }).prefix(3) {
          try ChartProfileDraft.add("[b]Security" + security.id, to: &comparison, in: document)
        }
        document.chartProfiles = [comparison,
          ChartProfileDraft.create(.performance, name: L10n.text("Portfolio review"),
            id: "screenshot-portfolio-return"),
          ChartProfileDraft.create(.assets, name: L10n.text("Portfolio review"),
            id: "screenshot-portfolio-assets")]
      }
      if scene.showsSecurityPositions, let security = document.securities.first {
        // Ten shares at €100 in each portfolio, with gains of +€100 and −€50.
        document.securities[0].prices.append(Price(date: "2025-12-31", value: "100"))
        document.portfolios = [
          Portfolio(id: "a", name: "Portfolio A", referenceAccountId: document.accounts.first?.id),
          Portfolio(id: "b", name: "Portfolio B", referenceAccountId: document.accounts.first?.id),
        ]
        document.transactions = document.portfolios.map { portfolio in
          Transaction(id: "delivery-\(portfolio.id)", ownerType: "portfolio", ownerId: portfolio.id,
            type: "DELIVERY_INBOUND", date: "2025-01-02", amount: portfolio.id == "a" ? "900" : "1050",
            currency: "EUR", shares: "10", securityId: security.id)
        }
      }
      if scene.id.hasPrefix("security-selection"), !document.securities.isEmpty {
        document.securities[0].feed = "YAHOO"
        document.securities[0].ticker = "TESTX"
        document.securities += [
          Security(id: "screenshot-selection-bonds", name: "Example Bond Fund", currency: "EUR",
            ticker: "EXB", prices: [Price(date: "2025-06-30", value: "51.20")]),
          Security(id: "screenshot-selection-world", name: "Example World Fund", currency: "EUR",
            ticker: "EXW", prices: [Price(date: "2025-06-30", value: "118.35")]),
        ]
      }
      // Presentation-only fixture state: preserve all original financial inputs.
      if document.watchlists.isEmpty {
        document.watchlists = [Watchlist(id: "screenshot-watchlist", name: "Cockpit Example",
          securityIds: document.securities.map(\.id).sorted())]
      }
      if scene.id == "watchlist-edit" {
        // The public sample supplies the first of 40 unassigned securities.
        document.securities.append(Security(id: "gamma", name: "Gamma", currency: "EUR"))
        document.securities += (1...38).map { Security(id: "fund-\($0)", name: "Fund \($0)", currency: "EUR") }
        let active = ["Alpha", "Beta"].map { Security(id: $0.lowercased(), name: $0, currency: "EUR") }
        let archived = (1...10).map {
          Security(id: "archived-\($0)", name: "Archived Fund \($0)", currency: "EUR", retired: true)
        }
        let members = active + archived
        document.securities += members
        document.watchlists = [Watchlist(id: "preview-watchlist", name: "Aktien", securityIds: members.map(\.id))]
      }
      if scene.id == "watchlist-long-names" || scene.id.hasPrefix("watchlist-narrow") {
        document.watchlists = [
          Watchlist(id: "screenshot-long-watchlist", name: L10n.text("Cryptocurrencies"),
            securityIds: document.securities.map(\.id).sorted()),
          Watchlist(id: "screenshot-second-watchlist", name: "Cockpit Example Watchlist",
            securityIds: []),
        ]
      }
      if scene.id.hasPrefix("dashboard-chart-settings") || scene.id.hasPrefix("dashboard-editor-library") {
        let profile = ChartProfileDraft.create(.performance, name: "Benchmark",
          id: "screenshot-dashboard-profile")
        document.chartProfiles = (document.chartProfiles ?? []) + [profile]
        var chart = newDashboardWidget(.returnChart)
        chart.configuration["REPORTING_PERIOD"] = "X"
        document.dashboards.insert(Dashboard(id: "screenshot-dashboard-chart-settings",
          name: L10n.text("Overview"), columns: [
            DashboardColumn(widgets: [
              chart, newDashboardWidget(.calculation), newDashboardWidget(.irr), newDashboardWidget(.ttwr),
              newDashboardWidget(.assetChart),
            ]),
            DashboardColumn(widgets: [
              newDashboardWidget(.assetChart), newDashboardWidget(.calculation),
              newDashboardWidget(.ttwr), newDashboardWidget(.returnChart), newDashboardWidget(.maxDrawdown),
            ]),
          ]), at: 0)
      }
      if scene.id == "dashboard-empty" {
        document.dashboards = []
      } else if document.dashboards.isEmpty {
        document.dashboards = [Dashboard(id: "screenshot-dashboard", name: "Cockpit Example", columns: [
          DashboardColumn(widgets: [DashboardWidget(type: "TOTAL_SUM"), DashboardWidget(type: "TTWROR")]),
          DashboardColumn(widgets: [DashboardWidget(type: "INVESTED_CAPITAL"), DashboardWidget(type: "DELTA")]),
        ])]
      }
      if scene.id.hasPrefix("classification-") || scene.id.hasPrefix("allocation-comparison") {
        if scene.id.hasPrefix("classification-") {
          document.accounts += [
            Account(id: "screenshot-archived-cash", name: "Archived savings", currency: "EUR", retired: true),
            Account(id: "screenshot-archived-usd", name: "Archived USD", currency: "USD", retired: true),
          ]
          document.securities += [
            Security(id: "screenshot-archived-security", name: "Archived security", currency: "EUR", retired: true),
          ]
        }
        document.taxonomies = [Taxonomy(
          id: "screenshot-classification", name: "Cockpit Example",
          root: Classification(id: "screenshot-root", name: "Cockpit Example", weight: "10000", children: [
            Classification(id: "screenshot-securities", name: L10n.text("Securities"), weight: "7000",
              assignments: document.securities.map { ClassificationAssignment(vehicleId: $0.id, weight: "10000") }),
            Classification(id: "screenshot-accounts", name: L10n.text("Accounts"), weight: "3000",
              assignments: document.accounts.map { ClassificationAssignment(vehicleId: $0.id, weight: "10000") }),
          ]))]
        if scene.id == "classification-editor-reorder" {
          document.taxonomies[0].root.children[0].children = [
            Classification(id: "screenshot-subcategory", name: L10n.text("Category") + " 1", weight: "5000"),
            Classification(id: "screenshot-second-subcategory", name: L10n.text("Category") + " 2", weight: "5000"),
          ]
        } else if scene.id == "classification-editor-main" {
          document.taxonomies[0].root = document.taxonomies[0].root.children[0]
          document.taxonomies[0].root.weight = "10000"
        }
      }
      if scene.id.hasPrefix("allocation-comparison") {
        // Include zero-value categories and enough rows to catch clipped table footers.
        document.taxonomies[0].root.children += (3...8).map { index in
          Classification(id: "screenshot-category-\(index)",
            name: L10n.text("Category") + " \(index)", weight: "0")
        }
        if scene.id == "allocation-comparison-open" {
          document.taxonomies[0].root.children[1].weight = "2000"
        } else if scene.id == "allocation-comparison-excessive" {
          document.taxonomies[0].root.children[1].weight = "4000"
        } else if scene.id == "allocation-comparison-unassigned" {
          for index in document.taxonomies[0].root.children[0].assignments.indices {
            document.taxonomies[0].root.children[0].assignments[index].weight = "9000"
          }
          document.taxonomies[0].root.children[1].assignments.removeAll()
        }
      }
      if scene.id == "groups-empty" {
        document.portfolioGroups = []
      } else if scene.section == .groups, document.portfolioGroups?.isEmpty != false {
        document.portfolioGroups = [PortfolioGroup(
          id: "screenshot-group", name: "Cockpit Example",
          portfolioIds: document.portfolios.map(\.id).sorted(),
          accountIds: document.accounts.map(\.id).sorted())]
      }
      if scene.id.hasPrefix("group-editor") {
        document.accounts += [
          Account(id: "screenshot-inactive-cash", name: "Archived cash", currency: "EUR", retired: true),
          Account(id: "screenshot-inactive-usd", name: "Archived USD", currency: "USD", retired: true),
        ]
        document.portfolios += [
          Portfolio(id: "screenshot-inactive-depot", name: "Archived investments", retired: true),
          Portfolio(id: "screenshot-inactive-shares", name: "Archived shares", retired: true),
        ]
        document.portfolioGroups = [PortfolioGroup(
          id: "screenshot-group", name: "Cockpit Example",
          portfolioIds: ["screenshot-inactive-depot", "screenshot-inactive-shares"],
          accountIds: ["screenshot-inactive-cash", "screenshot-inactive-usd"],
          accountWeights: ["screenshot-inactive-cash": 2500])]
      }
      if ["index-currency-repair", "quote-warnings", "data-check"].contains(scene.id) {
        document.securities += [
          Security(id: "screenshot-sp500", name: "S&P 500", currency: "EUR", ticker: "^GSPC",
            feed: "YAHOO", prices: [Price(date: "2025-12-30", value: "6000")]),
          Security(id: "screenshot-nasdaq", name: "NASDAQ 100", currency: "EUR", ticker: "^NDX",
            feed: "YAHOO", prices: [Price(date: "2025-12-30", value: "21000")]),
        ]
      }
      if scene.id.hasPrefix("security-edit-paused") || scene.id == "security-edit-resumed" {
        // Security editor scenes select the lowest ID in the public fixture.
        var manual = Security(id: "00000000-0000-4000-8000-000000000004", name: "OpenAI",
          currency: "USD", feed: "MANUAL", latestFeed: "MANUAL")
        manual.skipsQuoteUpdates = scene.id != "security-edit-resumed"
        document.securities.append(manual)
      }
      if ["security-edit-manual-quotes", "data-check"].contains(scene.id),
        let index = document.securities.indices.min(by: { document.securities[$0].id < document.securities[$1].id }) {
        document.securities[index].skipsQuoteUpdates = true
      }
      if scene.id.hasPrefix("security-chart-"),
        let first = document.securities.sorted(by: { $0.id < $1.id }).first,
        let index = document.securities.firstIndex(where: { $0.id == first.id }) {
        // The latest quote labels the visible chart header; the plot still has its own accessible title.
        document.securities[index].latest = Price(date: "2025-12-31", value: "130.25")
        document.securities[index].latestDetails = LatestQuoteDetails(high: "131", low: "129", volume: "2223")
        if scene.id == "security-chart-latest" {
          document.securities[index].prices = first.prices.filter { $0.date < "2025-12-31" }
        }
        if scene.id == "security-chart-same-date", let date = first.prices.map(\.date).max() {
          document.securities[index].latest?.date = date
        }
        if scene.id == "security-chart-older-latest" {
          document.securities[index].latest?.date = "2025-01-02"
        }
        if scene.id == "security-chart-latest-only" || scene.id == "security-chart-empty" {
          document.securities[index].prices = []
        }
        if scene.id == "security-chart-history-only" || scene.id == "security-chart-empty" {
          document.securities[index].latest = nil
          document.securities[index].latestDetails = nil
        }
      }
      if estateDesignSections[estateID] != nil {
        var properties = estateDesignProperties()
        if estateID.hasPrefix("estate-design-loans"), let index = properties.indices.last {
          let history = estateDesignLoanEntries(for: properties[index])
          properties[index].entries += history
        }
        document.realEstate = properties
        if estateID.hasPrefix("estate-design-journal") { configureEstateDesignJournal(&document) }
      } else if estateID.hasPrefix("estate-") {
        RealEstateExample.add(to: &document)
      }
      if ["estate-construction-installments", "estate-construction-funding", "estate-installment-payment"].contains(estateID) {
        document.realEstate?.append(constructionInstallmentsExample(
          includePayments: estateID != "estate-construction-installments",
          firstDrawAmount: scene.id == "estate-construction-installments-partial" ? "60000" : "107500"))
      } else if ["estate-financing", "estate-financing-complete", "estate-financing-movements",
          "estate-construction", "estate-construction-confirmed"].contains(estateID) {
        var property = try RealEstateExample.workbook()
        for index in property.entries.indices {
          let entry = property.entries[index]
          let values: [String: String] = switch entry.kind {
          case .acquisition: ["unitPrice": "370000", "parkingPrice": "30000", "fees": "22000",
            "transferTax": "14000", "notary": "6000", "registry": "2000", "buildingShare": "80"]
          case .loan:
            entry.values["workbookKey"] == "bank"
              ? ["rate": "3.6", "monthly": "1150", "fixedYears": "10"]
              : ["rate": "2.5", "monthly": "560", "fixedYears": "10", "interestOnly": "1"]
          default: [:]
          }
          property.entries[index].values.merge(values) { _, new in new }
        }
        if let date = property.plannedConstructionEnd {
          property.entries.append(.init(kind: .milestone, name: L10n.text("Final installment"),
            day: date, planned: true, values: ["rate": "100", "status": "scheduled"]))
        }
        if estateID == "estate-construction-confirmed",
          let loan = property.entries.first(where: { $0.kind == .loan && $0.planned }),
          let milestone = property.entries.first(where: { $0.kind == .milestone }) {
          property.entries.append(.init(kind: .draw, name: L10n.text("Disbursement"), day: "2026-09-25",
            values: ["amount": "107500", "milestoneID": milestone.id.uuidString], relatedID: loan.id))
        }
        if ["estate-financing", "estate-financing-complete", "estate-financing-movements"].contains(estateID),
          let kfw = property.entries.firstIndex(where: { $0.kind == .loan && $0.values["workbookKey"] == "kfw" }),
          let bank = property.entries.firstIndex(where: { $0.kind == .loan && $0.values["workbookKey"] == "bank" }) {
          property.entries[kfw].planned = false
          property.entries[bank].planned = false
          let fromStart = estateID == "estate-financing-movements"
          property.entries[kfw].tracksLoanFromStart = fromStart
          property.entries[bank].tracksLoanFromStart = fromStart
          let loan = property.entries[kfw]
          property.entries.append(.init(kind: .draw, name: L10n.text("Disbursement"),
            day: "2026-09-25", values: ["amount": "105000"], relatedID: loan.id))
          if !fromStart {
            property.entries.append(.init(kind: .balance, name: L10n.text("Confirmed loan balance"),
              day: "2026-09-25", values: ["amount": "105000"], relatedID: loan.id))
          }
          if estateID == "estate-financing-complete" {
            property.entries.append(.init(kind: .balance, name: L10n.text("Confirmed loan balance"),
              day: "2026-10-29", values: ["amount": "0"], relatedID: property.entries[bank].id))
          }
          property.entries.append(.init(kind: .constructionInterest, name: L10n.text("Construction-period interest"),
            day: "2026-09-30", values: ["amount": "180.25", "category": "construction"], relatedID: loan.id))
          property.entries.append(.init(kind: .constructionInterest, name: L10n.text("Construction-period interest"),
            day: "2026-10-28", values: ["amount": "225.50", "category": "construction"], relatedID: loan.id))
        }
        document.realEstate?.append(property)
      }
      // Keep gaps for the valuation and debt actions visible in the combined report.
      if estateID == "estate-overview-incomplete" {
        document.realEstate?.append(RealEstateProperty(name: "Property with incomplete records"))
      }
      if estateID == "estate-overview-fx-history" {
        document.realEstate?.append(RealEstateProperty(name: "Foreign property", currency: "CHF", debtFree: true,
          entries: [.init(kind: .valuation, name: "Appraisal", day: "2026-02-15", values: ["amount": "180000"])]))
        document.exchangeRates = (document.exchangeRates ?? []) + [
          .init(date: "2026-10-31", baseCurrency: "CHF", currency: "EUR", rate: "1.05")
        ]
      }
      if ["estate-overview-classification", "estate-overview-components"].contains(estateID) {
        document.realEstate?.append(constructionInstallmentsExample(firstDrawAmount: "40000"))
      }
      if ["estate-overview-dark", "estate-overview-classification", "estate-overview-components"].contains(estateID) {
        let stocks = document.securities.prefix(1).map { security in
          Classification(id: "example-stock", name: security.name,
            assignments: [.init(vehicleId: security.id, weight: "9000")])
        }
        let groups = [
          Classification(id: "stocks", name: L10n.text("Stocks"), children: stocks),
          Classification(id: "crypto", name: L10n.text("Cryptocurrencies")),
          Classification(id: "cash", name: L10n.text("Cash"),
            assignments: document.accounts.prefix(1).map { .init(vehicleId: $0.id, weight: "10000") }),
          Classification(id: "metals", name: L10n.text("Precious metals"))
        ]
        document.taxonomies = [Taxonomy(id: "asset-classes", name: L10n.text("Asset composition"),
          root: Classification(id: "asset-root", name: L10n.text("Asset composition"), children: groups))]
      }
      if ["estate-workbook-update", "estate-activation", "estate-workbook-actual"].contains(estateID) {
        var workbook = try RealEstateExample.workbook()
        if estateID == "estate-workbook-update" {
          for index in workbook.entries.indices { workbook.entries[index].values["workbookKey"] = nil }
        }
        document.realEstate?.append(workbook)
      }
      if ["estate-journal", "estate-cashflow", "estate-units", "estate-rental"].contains(estateID),
        var properties = document.realEstate, let index = properties.indices.first {
        if ["estate-journal", "estate-cashflow"].contains(estateID),
          let loan = properties[index].entries.first(where: { $0.kind == .loan }) {
          properties[index].entries.append(.init(kind: .draw, name: "Example loan drawdown",
            day: "2026-10-20", values: ["amount": "1000"], relatedID: loan.id))
        } else {
          let unit = RealEstateEntry(kind: .unit, name: "Apartment 5", day: "2027-09-01",
            values: ["area": "64", "rooms": "2"])
          properties[index].entries += [unit, .init(kind: .lease, name: "RH-05", day: unit.day,
            values: ["amount": "800"], relatedID: unit.id)]
        }
        document.realEstate = properties
      }
      try store.save(document, name: "Cockpit Example", description: "Public screenshot fixture")
      let model = ["launch", "portfolio-opening", "walkthrough-welcome", "walkthrough-file", "walkthrough-overview-empty"].contains(scene.id)
        ? AppModel(dataDirectory: database.deletingLastPathComponent(), catalogDefaults: nil)
        : AppModel(store: store)
      if scene.id == "portfolio-list" {
        model.documentSession.openPreviewDatabase(database)
        model.documentSession.closeDatabase()
      }
      let formatter = ISO8601DateFormatter()
      model.valuationDate = formatter.date(from: scene.id.hasPrefix("estate-")
        ? "2026-10-31T12:00:00Z" : "2025-12-31T12:00:00Z")!
      if estateDesignSections[estateID] != nil {
        model.valuationDate = formatter.date(from: "2026-11-27T12:00:00Z")!
      }
      model.customStartDate = formatter.date(from: "2025-01-01T12:00:00Z")!
      if scene.id == "overview-custom-narrow" { model.period = .custom }
      if scene.id.hasPrefix("payments-matrix") {
        model.valuationDate = formatter.date(from: "2025-06-30T12:00:00Z")!
      }
      if scene.id == "payments-matrix-short" {
        model.period = .quarter
      }
      if scene.id.hasPrefix("readme-") {
        model.valuationDate = formatter.date(from: "2026-11-06T12:00:00Z")!
        model.period = scene.id == "readme-payments" ? .all : .year
      }
      model.selection = scene.section ?? .overview
      if scene.section != nil { model.status = L10n.text("Saved locally") }
      if ["quote-warnings", "data-check"].contains(scene.id) {
        var issues = QuoteCurrencyIssues()
        for listing in document.securities where ["^GSPC", "^NDX"].contains(listing.ticker ?? "") {
          let conflict = QuoteCurrencyConflict(provider: "Yahoo", quoted: "USD", expected: "EUR")
          issues.append(conflict, security: listing, latest: false)
          issues.append(conflict, security: listing, latest: true)
        }
        model.marketDataCoordinator.quoteNotices = issues.warnings
      }
      let editsSecurity = scene.id.hasPrefix("security-edit")
      let opensSecurity = editsSecurity || scene.showsSecurityPositions
        || ["security-detail-loading", "readme-security"].contains(scene.id)
        || scene.id.hasPrefix("security-chart-")
      let focusedSecurity = opensSecurity ? document.securities.min { $0.id < $1.id } : nil
      let hidesValues = scene.id.hasSuffix("-privacy")
      let walkthroughStep = scene.id.hasPrefix("walkthrough-")
        ? WalkthroughStep(rawValue: String(scene.id.split(separator: "-")[1])) : nil
      let walkthroughState = WalkthroughState(step: walkthroughStep ?? .welcome)
      if let section = walkthroughStep?.section { model.selection = section }
      if walkthroughStep == .finish { model.selection = .overview }
      let pdfPreview = scene.id == "readme-pdf-import" ? try pdfPreview(model: model) : nil
      let sidebar = SidebarPreferences(initial: sidebarLayout(for: scene.id))
      let bookingDateRange: ClosedRange<Date>? = scene.id.hasPrefix("transactions-date-filter")
        ? WorkbenchFormat.day("2025-01-01")!...WorkbenchFormat.day("2025-12-31")! : nil
      let bookingScope: BookingJournalScope = ["transactions-scope", "journal-toolbar-narrow"].contains(scene.id)
        ? document.accounts.first.map { .owner(.account($0.id)) } ?? .all : .all
      let performanceTab: AnalysisTab = switch scene.id {
      case "risk-chart-controls-dark", "risk-return": .risk
      case "benchmark-chart-controls": .benchmark
      case "performance-income-controls", "performance-income-loading": .income
      case "performance-securities-controls", "performance-securities-loading",
        "performance-securities-narrow": .securities
      default: .returns
      }
      let ledgerDetail: LedgerDetailTarget? =
        if scene.id.hasPrefix("account-balance-chart") || ["ledger-account-edit", "ledger-booking-new"].contains(scene.id) {
          document.accounts.first.map { .account($0.id) }
        } else if scene.id.hasPrefix("portfolio-") || scene.id == "readme-accounts" {
          document.portfolios.first.map { .portfolio($0.id) }
        } else { nil }
      let contextualImport = scene.id == "account-import" ? document.accounts.first.map {
        BookingImportLaunch(project: model.documentIdentity, target: .account($0.id), format: .csv)
      } : nil
      let ledgerEditor: NativeEditor? = switch scene.id {
      case "ledger-account-edit": document.accounts.first.map { .account($0) }
      case "ledger-booking-new": .transaction(nil, context: BookingContext(owner: ledgerDetail))
      case "ledger-portfolio-new": .portfolio(nil)
      default: nil
      }
      let standardEstateSection: RealEstateSection? = switch estateID {
      case "estate-holdings", "estate-holdings-privacy", "estate-holdings-dark", "estate-property",
        "estate-workbook-update", "estate-activation", "estate-workbook-actual": .inventory
      case "estate-units": .units
      case "estate-rental": .rental
      case "estate-journal", "estate-rent-editor": .journal
      case "estate-financing", "estate-financing-complete", "estate-financing-movements": .financing
      case "estate-construction", "estate-construction-confirmed", "estate-construction-installments", "estate-construction-funding",
        "estate-installment-payment": .construction
      case "estate-valuations": .values
      case "estate-cashflow": .cashFlow
      default: nil
      }
      let estateSection = estateDesignSections[estateID] ?? standardEstateSection
      let estateObjectID: UUID? = switch estateID {
      case "estate-property", "estate-rent-editor", "estate-design-property": document.realEstate?.first?.id
      case "estate-construction", "estate-construction-confirmed", "estate-construction-installments", "estate-construction-funding",
        "estate-installment-payment", "estate-design-loans-scoped", "estate-design-loans-history",
        "estate-design-loans-activity", "estate-design-loans-add", "estate-design-loans-payment", "estate-design-loans-payoff",
        "estate-financing", "estate-financing-complete", "estate-financing-movements",
        "estate-workbook-update", "estate-activation", "estate-workbook-actual":
        document.realEstate?.last?.id
      default: nil
      }
      let estateWorkbook: RealEstateProperty? = if estateID == "estate-workbook-update" {
        try RealEstateExample.workbook(updated: true)
      } else { nil }
      let estateEditor: RealEstateKind? = switch estateID {
      case "estate-rent-editor": .rent
      case "estate-activation": .acquisition
      case "estate-workbook-actual": .expense
      default: nil
      }
      let view = RootView(
        model: model, hidesFinancialValues: .constant(hidesValues),
        screenshotSecurity: focusedSecurity?.id,
        screenshotAllocationComparison: scene.id.hasPrefix("allocation-comparison") || scene.id == "readme-allocation",
        screenshotQuoteWarnings: ["quote-warnings", "data-check"].contains(scene.id),
        screenshotPaymentsMatrix: scene.id.hasPrefix("payments-matrix") || scene.id == "readme-payments",
        screenshotPerformanceTab: performanceTab,
        showsEmptyWorkbench: walkthroughStep?.isWorkbench == true || walkthroughStep == .finish,
        sidebarPreferences: sidebar,
        startsEditingSidebar: scene.id.hasPrefix("sidebar-editing") || scene.id == "sidebar-manage"
          || scene.id == "estate-sidebar-editing" || scene.id == "estate-overview-sidebar-editing",
        startsWithSidebar: scene.id != "sidebar-toolbar-divider-hidden",
        startsWithWorkspaceSettings: scene.id == "estate-sidebar-settings",
        screenshotLedgerDetail: ledgerDetail,
        screenshotInspectorSelection: scene.id.hasPrefix("security-selection") || scene.id == "readme-securities"
          ? document.securities.first?.id
          : journalSelection ?? (scene.id == "readme-journal"
            ? document.transactions.max { $0.date < $1.date }?.id
            : scene.id.hasPrefix("plan-inline") ? document.plans.first?.id : nil),
        screenshotContextualImport: contextualImport, screenshotEditor: ledgerEditor,
        screenshotAdditionalSecuritySelection: scene.id == "security-selection-multiple"
          ? "screenshot-selection-bonds" : nil,
        screenshotQuotePeriod: scene.id.hasPrefix("security-chart-custom") ? .custom
          : scene.id == "security-chart-month" ? .month
          : scene.id == "security-chart-quarter" ? .quarter
          : scene.id == "security-chart-ytd" ? .yearToDate
          : scene.id == "security-chart-all" ? .all : .year,
        screenshotBookingDateRange: bookingDateRange,
        screenshotDashboardChartSettings: scene.id.hasPrefix("dashboard-chart-settings"),
        screenshotDashboardLibrary: scene.id.hasPrefix("dashboard-editor-library"),
        screenshotTradeSelection: scene.id.hasPrefix("trade-inspector"),
        screenshotPlanPreviewThrough: scene.id.hasPrefix("plan-inline")
          ? WorkbenchFormat.day(scene.id == "plan-inline" ? "2024-12-15" : "2025-03-15") : nil,
        screenshotPlanMonthSheet: scene.id == "plan-inline-book-month",
        screenshotBookingScope: bookingScope,
        screenshotConversionDate: scene.id.hasPrefix("currency-converter")
          ? WorkbenchFormat.day("2026-11-13") : nil,
        screenshotSecuritiesHoldings: scene.id == "securities-holdings-loading",
        previewWritePhase: ["portfolio-updating", "settings-portfolio-saving"].contains(scene.id) ? .saving : nil,
        screenshotEstateSection: estateSection,
        initialWorkspace: estateID.hasPrefix("estate-overview") ? .combined : estateSection == nil ? .portfolio : .realEstate,
        screenshotEstateObjectID: estateObjectID,
        screenshotEstateEditorKind: estateEditor,
        screenshotEstateWorkbook: estateWorkbook,
        screenshotEstateMaintenance: estateID == "estate-design-maintenance",
        screenshotEstateWealthComponents: estateID == "estate-overview-components")
        .environment(\.previewsEstateCashBookings, estateID == "estate-design-cash-flow-bookings")
        .environment(\.previewsEstateLoanDetail, estateID == "estate-design-loans-history" ? .history
          : estateID == "estate-design-loans-activity" ? .activity : nil)
        .overlay {
          if estateID == "estate-design-cash-flow-editor", let property = document.realEstate?.first {
            Color.black.opacity(0.18)
            EstateCashPaymentPreview(property: property, document: document, day: WorkbenchFormat.iso(model.valuationDate))
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if ["estate-design-journal-editor", "estate-design-journal-assignment"].contains(estateID),
            let property = document.realEstate?.last
          {
            Color.black.opacity(0.18)
            EstateJournalEditorPreview(property: property, document: document,
              assignment: estateID == "estate-design-journal-assignment")
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if let kind = estateDesignLoanEditors[estateID], let property = document.realEstate?.last {
            Color.black.opacity(0.18)
            EstateLoanEditorPreview(property: property, document: document, kind: kind,
              day: WorkbenchFormat.iso(model.valuationDate))
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if ["estate-design-unit-editor", "estate-design-unit-add"].contains(estateID),
            let property = document.realEstate?.first,
            let unit = property.entries.first(where: { $0.kind == .unit })
          {
            let adding = estateID == "estate-design-unit-add"
            let day = WorkbenchFormat.iso(model.valuationDate)
            Color.black.opacity(0.18)
            EstateUnitEditor(property: property, entry: adding ? RealEstateEntry(kind: .unit, name: "", day: day) : unit,
              document: document, reportingDay: day, isNew: adding,
              choices: adding ? (document.realEstate ?? []) : [], remove: adding ? nil : { true }
            ) { _, _ in true }
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if estateID == "estate-installment-payment", let property = document.realEstate?.last {
            Color.black.opacity(0.18)
            EstateInstallmentPaymentPreview(property: property, document: document)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if estateID == "estate-design-valuation-detail", let property = document.realEstate?.last,
            let valuation = property.entries.first(where: { $0.kind == .valuation && !$0.planned })
          {
            Color.black.opacity(0.18)
            EstateValuationEditor(property: property, entry: valuation, document: document, remove: { true }) { _ in true }
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id.hasPrefix("chart-profiles") {
            Color.black.opacity(0.18)
            ChartProfilesSheet(model: model, initialSet: .performance,
              initialProfileId: "screenshot-chart-profile", onSave: { _ in })
              .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
              .overlay {
                RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
                  .strokeBorder(WorkbenchStyle.panelBorder)
              }
              .shadow(color: .black.opacity(0.20), radius: 16, y: 8)
          }
          if scene.id == "transaction-import-sheet" {
            Color.black.opacity(0.18)
            BookingImportPanel(model: model, kind: .csv, close: {})
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if let pdfPreview {
            Color.black.opacity(0.18)
            PDFImportPreviewSheet(item: pdfPreview, model: model, onCommit: {},
              initialSelection: pdfPreview.initialReview.selection.preview.transactions.first?.id)
              .environment(\.hidesFinancialValues, hidesValues)
              .background(WorkbenchStyle.background)
              .clipShape(RoundedRectangle(cornerRadius: 14))
              .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
          }
          if scene.id == "security-discovery" || scene.id == "security-new" || editsSecurity {
            Color.black.opacity(0.18)
            Group {
              if scene.id == "security-discovery" {
                SecurityDiscoverySheet(model: model, openExisting: { _ in })
              } else {
                EntityEditor(editor: .security(editsSecurity ? focusedSecurity : nil),
                  session: EditorSession(document: DocumentStamp(model)), model: model)
                  .environment(\.hidesFinancialValues, hidesValues)
              }
            }
            .background(.background)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id == "sidebar-manage" {
            Color.black.opacity(0.18)
            SidebarEntryManager(workspace: .portfolio, layout: .constant(sidebar.layout()), close: {})
              .tint(WorkbenchStyle.accent)
              .background(.background)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id.hasPrefix("booking-") {
            Color.black.opacity(0.18)
            TransactionEditor(
              row: nil,
              context: BookingContext(
                owner: scene.id == "booking-deposit"
                  ? document.accounts.first.map { .account($0.id) }
                  : document.portfolios.first.map { .portfolio($0.id) },
                type: scene.id == "booking-deposit" ? "DEPOSIT" : scene.id == "booking-sale" ? "SELL" : "BUY",
                securityId: document.securities.first(where: { $0.currency == "EUR" })?.id),
              session: EditorSession(document: DocumentStamp(model)), model: model,
              initialDraft: BookingEditorDraft(
                date: "2025-06-30", time: scene.id == "booking-deposit" ? "" : "09:30",
                shares: "10", quote: "17,952", fees: "1,00", taxes: "0,00"))
              .environment(\.assetVisibility, .all)
              .environment(\.hidesFinancialValues, hidesValues)
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id == "watchlist-edit" {
            Color.black.opacity(0.18)
            WatchlistSheet(row: document.watchlists.first, model: model)
              .environment(\.assetVisibility, .active)
              .tint(WorkbenchStyle.accent)
              .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id.hasPrefix("plan-editor-") {
            Color.black.opacity(0.18)
            PlanSheet(row: document.plans.first, model: model,
              initialDate: WorkbenchFormat.day("2025-02-01"))
              .environment(\.assetVisibility, .all)
              .environment(\.hidesFinancialValues, hidesValues)
              .tint(WorkbenchStyle.accent)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id == "transactions-scope" {
            VStack {
              HStack {
                BookingScopeMenu(document: document, scope: .constant(bookingScope))
                  .background(WorkbenchStyle.panel)
                  .clipShape(RoundedRectangle(cornerRadius: 14))
                  .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                Spacer()
              }
              Spacer()
            }.padding(.leading, 570).padding(.top, 122)
          }
          if scene.id == "allocation-scope" {
            VStack {
              HStack {
                Spacer()
                ReportScopeMenu(document: document, scope: .constant(.client))
                  .clipShape(RoundedRectangle(cornerRadius: 14))
                  .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
              }
              Spacer()
            }.padding(.trailing, 30).padding(.top, 130)
          }
          if scene.id == "index-currency-repair" {
            Color.black.opacity(0.18)
            IndexCurrencyRepairSheet(model: model)
              .background(.background)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id.hasPrefix("group-editor") {
            Color.black.opacity(0.18)
            PortfolioGroupEditor(
              original: document.portfolioGroups?.first, model: model,
              showInactive: scene.id == "group-editor-inactive", onSave: { _ in })
              .environment(\.hidesFinancialValues, scene.id == "group-editor-privacy")
              .tint(WorkbenchStyle.accent)
              .background(.background)
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
          }
          if scene.id.hasPrefix("classification-") {
            let securitiesSelected = ["classification-editor-assignments", "classification-editor-reorder"].contains(scene.id)
            Color.black.opacity(0.18)
            TaxonomySheet(
              row: document.taxonomies.first, model: model,
              selectedCategory: securitiesSelected ? "screenshot-securities"
                : ["classification-editor-accounts", "classification-editor-inactive", "classification-editor-all"].contains(scene.id)
                  ? "screenshot-accounts" : nil,
              assignmentVisibility: scene.id == "classification-editor-inactive" ? .inactive
                : scene.id == "classification-editor-all" || scene.id.hasPrefix("classification-picker") ? .all : .active,
              previewsSaving: scene.id == "classification-editor-saving", onSave: { _ in })
              .environment(\.hidesFinancialValues, scene.id == "classification-editor-privacy")
              .clipShape(RoundedRectangle(cornerRadius: 18))
              .shadow(color: .black.opacity(0.20), radius: 24, y: 12)
              .overlay(alignment: .bottomTrailing) {
                if scene.id.hasPrefix("classification-picker"), let category = document.taxonomies.first?.root {
                  // Native popovers are separate windows and absent from cacheDisplay.
                  // Render the same picker content here; interactive placement is smoke-tested separately.
                  TaxonomyAssetPicker(
                    list: TaxonomyAssignmentList(document: document, assignments: [], visibility: .all),
                    visibility: .constant(.all),
                    categoryName: category.name, assign: { _ in }, cancel: {})
                    .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorkbenchStyle.panelBorder))
                    .shadow(color: .black.opacity(0.20), radius: 16, y: 6)
                    .offset(y: 100)
                }
              }
          }
        }
        .walkthroughGuide(state: walkthroughState, isPresented: walkthroughStep != nil,
          hasOpenDocument: model.databaseReady)
        .portfolioOpening(scene.id == "portfolio-opening")
        .onChange(of: model.period) { _, _ in
          if walkthroughStep != nil { walkthroughState.recordInteraction("period") }
        }
        .environment(\.colorScheme, scene.id.hasSuffix("-dark") ? .dark : .light)
        .environment(\.previewsReportLoading, scene.id.hasSuffix("-loading")
          || ["estate-holdings-loading-dark", "estate-holdings-loading-privacy"].contains(scene.id))
        .environment(\.previewsEstateProjectionLoading, scene.id == "estate-construction-partial")
        .environment(\.previewsEstateConstructionFundingTable, scene.id.hasPrefix("estate-construction-funding-table"))
        .environment(\.previewsExpandedUnassignedPositions, scene.id == "allocation-comparison-unassigned")
        .environment(\.controlActiveState, .inactive)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
      // Match the live window's proposed viewport; safe-area guide footers must not
      // make NSHostingController expand the screenshot to its unconstrained ideal height.
      let hosting = NSHostingController(rootView: view.frame(width: scene.size.width, height: scene.size.height))
      let window = CaptureWindow(contentViewController: hosting)
      window.title = "Cockpit Portfolio"
      window.setContentSize(scene.size)
      window.styleMask = [.titled, .closable, .miniaturizable]
      window.toolbarStyle = .unified
      window.titleVisibility = .hidden
      keepContentBelowTitleBar(window)
      window.ignoresMouseEvents = true
      window.disableCursorRects()
      window.center()
      window.orderFrontRegardless()
      window.makeFirstResponder(nil)
      let output = URL(fileURLWithPath: outputPath, isDirectory: true)
      try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
      Task { @MainActor in
        do {
          // Wait for the report task, then give SwiftUI two display cycles to settle.
          for _ in 0..<200 {
            if !model.busy { break }
            try await Task.sleep(for: .milliseconds(100))
          }
          guard !model.busy, model.error == nil else { throw CaptureError.reportFailed }
          try await Task.sleep(for: .seconds(2))
          if scene.id == "walkthrough-overview-month" {
            // Change the period after the first frame, matching the interactive regression.
            model.period = .month
            for _ in 0..<200 {
              if !model.busy { break }
              try await Task.sleep(for: .milliseconds(100))
            }
            try await Task.sleep(for: .milliseconds(200))
          }
          window.contentView?.layoutSubtreeIfNeeded()
          window.displayIfNeeded()
          let content = hosting.view
          guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
          else { throw CaptureError.renderFailed }
          content.cacheDisplay(in: content.bounds, to: bitmap)
          guard let png = bitmap.representation(using: .png, properties: [:])
          else { throw CaptureError.renderFailed }
          try png.write(to: output.appendingPathComponent("\(scene.id)@\(language).png"), options: .atomic)
          exit(0)
        } catch {
          fputs("Screenshot failed: \(error)\n", stderr)
          exit(1)
        }
      }
      app.run()
      withExtendedLifetime((window, hosting, model, store)) {}
    } catch {
      fputs("Screenshot failed: \(error)\n", stderr)
      exit(1)
    }
    return true
  }

  private static func pdfPreview(model: FeatureModel) throws -> PDFImportSheetItem {
    let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("src/reference/cases/pdf/genobroker/synthetic-kauf-abgestimmt.txt")
    guard let account = model.document.accounts.first, let portfolio = model.document.portfolios.first
    else { throw CaptureError.invalidArguments }
    let text = try String(contentsOf: fixture, encoding: .utf8)
    let batch = parsePDFBatch([
      PDFImportInput(id: "example-purchase", filename: "Example-purchase.pdf", text: text),
      PDFImportInput(id: "example-copy", filename: "Example-copy.pdf", text: text),
    ], context: ImportContext(accountId: account.id, portfolioId: portfolio.id,
      accountCurrency: account.currency))
    let review = PDFImportReview(batch, including: Set(batch.files.map(\.id)),
      findDuplicates: model.duplicateImportIds)
    return PDFImportSheetItem(batch: batch, document: DocumentStamp(model), initialReview: review)
  }

  private enum CaptureError: Error {
    case invalidArguments, reportFailed, renderFailed
  }

  // Key-window transitions and pointer hover animate native buttons/pickers even
  // when SwiftUI animations are disabled. Capture a consistently inactive window.
  private final class CaptureWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
  }
}
