import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// Resolve explicitly named CSV destinations against the document snapshot used for the preview.
public struct CSVNamedTargets: Sendable {
    private let accounts: [String: [Account]]
    private let portfolios: [String: [Portfolio]]

    public init(accounts: [Account], portfolios: [Portfolio]) {
        self.accounts = Dictionary(grouping: accounts, by: \.name)
        self.portfolios = Dictionary(grouping: portfolios, by: \.name)
    }

    func route(type: String, context: ImportContext, account: String, offsetAccount: String,
               portfolio: String, offsetPortfolio: String) throws
      -> (context: ImportContext, account: Account?, portfolio: Portfolio?, transfer: CSVTransferTargets?) {
        func clean(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
        let account = clean(account), offsetAccount = clean(offsetAccount)
        let portfolio = clean(portfolio), offsetPortfolio = clean(offsetPortfolio)
        func cash(_ name: String) throws -> Account {
            guard !name.isEmpty, let matches = accounts[name], matches.count == 1,
                  let match = matches.first, match.retired != true, !match.id.isEmpty else {
                throw PortfolioIOError.invalid("CSV: specify a unique active cash account for this row.")
            }
            return match
        }
        func depot(_ name: String) throws -> Portfolio {
            guard !name.isEmpty, let matches = portfolios[name], matches.count == 1,
                  let match = matches.first, match.retired != true, !match.id.isEmpty else {
                throw PortfolioIOError.invalid("CSV: specify a unique active securities account for this row.")
            }
            return match
        }
        let cashTarget: Account?, portfolioTarget: Portfolio?, transfer: CSVTransferTargets?
        let incompatible = PortfolioIOError.invalid("CSV: the populated destination columns do not match this booking type.")
        switch type {
        case "TRANSFER_IN", "TRANSFER_OUT":
            if portfolio.isEmpty && offsetPortfolio.isEmpty {
                let primary = try cash(account)
                cashTarget = primary; portfolioTarget = nil
                transfer = .accounts(primary: primary, secondary: try cash(offsetAccount))
            } else if account.isEmpty && offsetAccount.isEmpty {
                let primary = try depot(portfolio)
                cashTarget = nil; portfolioTarget = primary
                transfer = .portfolios(primary: primary, secondary: try depot(offsetPortfolio))
            } else { throw incompatible }
        case "BUY", "SELL":
            guard offsetAccount.isEmpty, offsetPortfolio.isEmpty else { throw incompatible }
            cashTarget = try cash(account); portfolioTarget = try depot(portfolio); transfer = nil
        case "DELIVERY_INBOUND", "DELIVERY_OUTBOUND":
            guard account.isEmpty, offsetAccount.isEmpty, offsetPortfolio.isEmpty else { throw incompatible }
            cashTarget = nil; portfolioTarget = try depot(portfolio); transfer = nil
        default:
            guard portfolio.isEmpty, offsetAccount.isEmpty, offsetPortfolio.isEmpty else { throw incompatible }
            cashTarget = try cash(account); portfolioTarget = nil; transfer = nil
        }
        var rowContext = context
        rowContext.accountId = cashTarget?.id ?? ""
        rowContext.accountCurrency = cashTarget?.currency
        rowContext.portfolioId = portfolioTarget?.id
        return (rowContext, cashTarget, portfolioTarget, transfer)
    }
}
