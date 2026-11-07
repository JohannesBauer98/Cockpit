import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

public struct IBFlexSourceAccount: Identifiable, Sendable {
    public let id: String
    public let currencies: [String]
}

public struct IBFlexStatementDestination: Sendable {
    public let accounts: [String: Account]
    public let portfolio: Portfolio?

    public init(accounts: [String: Account], portfolio: Portfolio? = nil) {
        self.accounts = accounts
        self.portfolio = portfolio
    }
}

struct IBFlexStatementScope {
    static let bookingTags = ["Trade", "CashTransaction", "CorporateAction", "SalesTax"]
    static let protectedTags = ["Transfer", "FxTransaction", "OptionEAE", "SLBActivity"]
    let rows: [String: [[String: String]]]

    init(_ node: XMLNodeModel) {
        var rows: [String: [[String: String]]] = [:]
        node.walk { rows[$0.name, default: []].append($0.attributes) }
        self.rows = rows
    }

    var accountIDs: Set<String> {
        Set((["FlexStatement", "AccountInformation"] + Self.bookingTags)
            .flatMap { rows[$0] ?? [] }.compactMap { $0["accountId"] }
            .filter { !$0.isEmpty })
    }

    var currencies: [String] {
        var values = Set(Self.bookingTags.flatMap { rows[$0] ?? [] }.compactMap { $0["currency"] })
        for row in rows["Trade"] ?? [] where row["assetCategory"] == "CASH" {
            values.formUnion((row["symbol"] ?? "").components(separatedBy: "."))
            if let commission = row["ibCommission"], let amount = Decimal(string: commission), amount != 0,
               let code = row["ibCommissionCurrency"] { values.insert(code) }
        }
        return values.filter { regexFirst($0, "^[A-Z]{3}$") != nil }.sorted()
    }
}

func ibFlexStatementScopes(_ text: String) throws -> [IBFlexStatementScope] {
    let root = try parseTree(text, expectedRoot: nil)
    guard ["FlexQueryResponse", "FlexStatements", "FlexStatement"].contains(root.name) else {
        throw PortfolioIOError.invalid("Kein IB-Flex-Statement")
    }
    var nodes: [XMLNodeModel] = []
    root.walk { if $0.name == "FlexStatement" { nodes.append($0) } }
    let document = IBFlexStatementScope(root)
    if nodes.isEmpty { return [document] }
    let scopes = nodes.map(IBFlexStatementScope.init)
    // A booking outside a statement or a nested statement must never be assigned to an account.
    guard scopes.allSatisfy({ $0.rows["FlexStatement"]?.count == 1 }),
          (IBFlexStatementScope.bookingTags + IBFlexStatementScope.protectedTags + ["AccountInformation"]).allSatisfy({ tag in
              (document.rows[tag]?.count ?? 0) == scopes.reduce(0) { $0 + ($1.rows[tag]?.count ?? 0) }
          }) else { throw PortfolioIOError.invalid("IB Flex: bookings are not grouped into separate statements.") }
    return scopes
}

public func inspectIBFlexSourceAccounts(_ text: String) throws -> [IBFlexSourceAccount] {
    let scopes = try ibFlexStatementScopes(text)
    guard scopes.count > 1 else { return [] }
    return try ibFlexSourceAccounts(scopes)
}

func ibFlexSourceAccounts(_ scopes: [IBFlexStatementScope]) throws -> [IBFlexSourceAccount] {
    let sources = try scopes.map { scope in
        guard scope.accountIDs.count == 1, let id = scope.accountIDs.first, id != "-", !scope.currencies.isEmpty else {
            throw PortfolioIOError.invalid("IB Flex: every statement needs one source account and an identified booking currency.")
        }
        return IBFlexSourceAccount(id: id, currencies: scope.currencies)
    }
    guard Set(sources.map(\.id)).count == sources.count else {
        throw PortfolioIOError.invalid("IB Flex: import repeated statements for the same source account separately.")
    }
    return sources
}
