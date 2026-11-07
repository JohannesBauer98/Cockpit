package enum AppSection: String, CaseIterable, Identifiable {
  case overview, securities, accounts, transactions, performance, allocation, plans, dashboards,
    watchlists, trades, payments, groups, currencies, transfer, settings
  package var id: String { rawValue }
  package var title: String {
    switch self {
    case .overview: L10n.text("Overview")
    case .securities: L10n.text("Securities")
    case .accounts: L10n.text("Accounts & Portfolios")
    case .transactions: L10n.text("Transactions")
    case .performance: "Performance"
    case .allocation: L10n.text("Allocation")
    case .plans: L10n.text("Investment Plans")
    case .dashboards: "Dashboards"
    case .watchlists: "Watchlists"
    case .trades: "Trades"
    case .payments: L10n.text("Payments")
    case .groups: L10n.text("Account Groups")
    case .currencies: L10n.text("Currencies")
    case .transfer: "Import & Export"
    case .settings: L10n.text("Settings")
    }
  }
  package var icon: String {
    switch self {
    case .overview: "square.grid.2x2"
    case .securities: "chart.line.uptrend.xyaxis"
    case .accounts: "building.columns"
    case .transactions: "list.bullet.rectangle"
    case .performance: "chart.xyaxis.line"
    case .allocation: "chart.pie"
    case .plans: "calendar.badge.clock"
    case .dashboards: "rectangle.3.group"
    case .watchlists: "star"
    case .trades: "arrow.left.arrow.right"
    case .payments: "banknote"
    case .groups: "folder"
    case .currencies: "dollarsign.arrow.circlepath"
    case .transfer: "arrow.up.arrow.down"
    case .settings: "slider.horizontal.3"
    }
  }
}
