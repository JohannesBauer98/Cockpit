import Foundation
import PortfolioCore

public struct BankTaxReconciliationMetadata: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case trade, dividend, tax }
    public var kind: Kind
    public var primaryTransactionId: String
    public var taxGrossAmount: String?
    public var preReconciliationUnits: [TransactionUnit]?
    public init(kind: Kind, primaryTransactionId: String, taxGrossAmount: String? = nil, preReconciliationUnits: [TransactionUnit]? = nil) {
        self.kind = kind; self.primaryTransactionId = primaryTransactionId; self.taxGrossAmount = taxGrossAmount
        self.preReconciliationUnits = preReconciliationUnits
    }
}

/// Pure selection-time reconciliation. The original per-file previews are never changed.
/// A failure returns the original financial rows with an error blocking the entire commit.
public typealias CommerzbankImportMetadata = BankTaxReconciliationMetadata

