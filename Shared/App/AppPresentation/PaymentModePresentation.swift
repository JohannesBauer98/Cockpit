import AppContracts
import PortfolioCore

extension PaymentMode {
  package var title: String {
    switch self {
    case .dividends: L10n.text("Dividends")
    case .interest: L10n.text("Interest")
    case .earnings: L10n.text("Income")
    case .taxes: L10n.text("Taxes")
    case .fees: L10n.text("Fees")
    case .saving: L10n.text("Savings")
    case .trades: L10n.text("Trading Profit and Loss")
    case .all: L10n.text("Total", key: "report.sum")
    }
  }
  package var usesGross: Bool { [.dividends, .interest, .earnings].contains(self) }
}
