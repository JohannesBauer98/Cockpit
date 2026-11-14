import PortfolioCore

package enum FirstBookingAction: Equatable {
  case addAccount
  case recordDeposit

  package init?(_ document: PortfolioDocument) {
    guard document.transactions.isEmpty else { return nil }
    self = document.accounts.contains { $0.retired != true } ? .recordDeposit : .addAccount
  }
}
