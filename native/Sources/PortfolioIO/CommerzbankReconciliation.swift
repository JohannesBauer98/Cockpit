// SPDX-License-Identifier: EPL-1.0
// Matching/amount semantics: PP 0.90.0 CommerzbankPDFExtractor.postProcessing.
// Ambiguous matches are rejected explicitly rather than choosing the first document.
import Foundation
import PortfolioCore

public struct CommerzbankImportMetadata: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case trade, dividend, tax }
    public var kind: Kind
    public var primaryTransactionId: String
    public var taxGrossAmount: String?
    public init(kind: Kind, primaryTransactionId: String, taxGrossAmount: String? = nil) {
        self.kind = kind; self.primaryTransactionId = primaryTransactionId; self.taxGrossAmount = taxGrossAmount
    }
}

/// Pure selection-time reconciliation. The original per-file previews are never changed.
/// A failure returns the original financial rows with an error blocking the entire commit.
public func reconcileCommerzbankImport(_ files: [ImportBatchFile], selection: ImportBatchSelection) -> ImportBatchSelection {
    guard selection.preview.errors.isEmpty else { return selection }
    var output = selection
    struct Entry { var file: ImportBatchFile; var metadata: CommerzbankImportMetadata; var transaction: Transaction }
    var groups: [String: [Entry]] = [:]
    do {
        for file in files where selection.selectedFileIds.contains(file.id) && file.preview.errors.isEmpty {
            guard let metadata = file.preview.commerzbank else { continue }
            guard file.preview.source == "Commerzbank AG", let transaction = file.preview.transactions.first(where: { $0.id == metadata.primaryTransactionId }),
                let security = transaction.securityId, transaction.date.count >= 10,
                selection.preview.transactions.contains(where: { $0.id == transaction.id })
            else { throw PortfolioIOError.invalid("Commerzbank-Dateizuordnung ist unvollständig; bitte erneut einlesen") }
            let allowed = metadata.kind == .trade ? ["BUY", "SELL"] : metadata.kind == .dividend ? ["DIVIDENDS"] : ["TAXES", "TAX_REFUND"]
            guard allowed.contains(transaction.type) else { throw PortfolioIOError.invalid("Commerzbank-Belegart passt nicht zur Buchung") }
            let key = security + "|" + transaction.date.prefix(10)
            groups[key, default: []].append(Entry(file: file, metadata: metadata, transaction: transaction))
        }
        var removed = Set<String>(), mergedFiles = Set<String>(), merged = 0
        for entries in groups.values {
            let main = entries.filter { $0.metadata.kind != .tax }, taxes = entries.filter { $0.metadata.kind == .tax }
            guard !main.isEmpty && !taxes.isEmpty else { continue }
            guard main.count == 1 && taxes.count == 1 else { throw PortfolioIOError.invalid("Commerzbank: mehrere Abrechnungen/Steuermitteilungen für dasselbe Wertpapier am selben Tag; passende Dateien einzeln auswählen") }
            let primary = main[0], tax = taxes[0]
            guard tax.transaction.type == "TAXES" else { throw PortfolioIOError.invalid("Commerzbank-Steuererstattung wird nicht automatisch mit einer Abrechnung verrechnet; getrennt auswählen") }
            guard tax.transaction.currency == primary.transaction.currency, tax.transaction.units.isEmpty,
                let index = output.preview.transactions.firstIndex(where: { $0.id == primary.transaction.id })
            else { throw PortfolioIOError.invalid("Commerzbank-Steuerwährung oder Steuereinheiten benötigen eine eigene Zuordnung") }
            var transaction = primary.transaction
            let taxAmount = decimalValue(try importNumber(tax.transaction.amount, locale: "en", precision: 2))
            guard taxAmount > 0 else { throw PortfolioIOError.invalid("Leere Commerzbank-Steuerbuchung kann nicht zusammengeführt werden") }
            if primary.metadata.kind == .dividend, let gross = tax.metadata.taxGrossAmount {
                _ = try importNumber(gross, locale: "en", precision: 2)
                guard decimalValue(gross) >= 0 else { throw PortfolioIOError.invalid("Negatives Commerzbank-Ertragsbrutto") }
                transaction.amount = gross
                try reconcileCommerzbankGross(&transaction)
            }
            let amount = decimalValue(transaction.amount) + (transaction.type == "BUY" ? taxAmount : -taxAmount)
            guard amount >= 0 else { throw PortfolioIOError.invalid("Commerzbank-Steuer überschreitet den zugehörigen Erlös") }
            transaction.amount = decimalString(amount)
            transaction.units.append(TransactionUnit(type: "TAX", amount: decimalString(taxAmount), currency: transaction.currency))
            try reconcileCommerzbankGross(&transaction)
            transaction.note = "Commerzbank · Abrechnung und Steuerbehandlung: \(primary.file.filename); \(tax.file.filename)"
            output.preview.transactions[index] = transaction
            let sourceIDs: Set<String> = [primary.file.id, tax.file.id]
            output.transactionSourceFileIds[transaction.id] = sourceIDs
            if primary.metadata.kind == .trade {
                guard let cross = transaction.crossEntryId else { throw PortfolioIOError.invalid("Commerzbank-Kauf/Verkauf ohne Gegenbuchung") }
                let counterparts = output.preview.transactions.indices.filter { output.preview.transactions[$0].crossEntryId == cross && output.preview.transactions[$0].id != transaction.id }
                guard counterparts.count == 1, output.preview.transactions[counterparts[0]].ownerType == "account" else { throw PortfolioIOError.invalid("Commerzbank-Gegenbuchung nicht eindeutig") }
                let counterpart = counterparts[0]
                output.preview.transactions[counterpart].amount = transaction.amount
                output.preview.transactions[counterpart].note = transaction.note
                output.transactionSourceFileIds[output.preview.transactions[counterpart].id] = sourceIDs
            }
            removed.insert(tax.transaction.id)
            mergedFiles.formUnion(sourceIDs); merged += 1
        }
        output.preview.transactions.removeAll { removed.contains($0.id) }
        for id in removed { output.transactionFileIds.removeValue(forKey: id); output.transactionSourceFileIds.removeValue(forKey: id) }
        if merged > 0 {
            let ambiguousNames = Set(files.filter { selection.selectedFileIds.contains($0.id) && !mergedFiles.contains($0.id) }.map(\.filename))
            let obsolete = Set(files.filter { mergedFiles.contains($0.id) && !ambiguousNames.contains($0.filename) }.flatMap { file in file.preview.warnings.filter { $0.hasPrefix("Commerzbank stellt die Steuerbehandlung separat") || $0.hasPrefix("Separate Commerzbank-Steuerbuchung:") }.map { "\(file.filename): \($0)" } })
            output.preview.warnings.removeAll { obsolete.contains($0) }
            output.preview.warnings.append("Commerzbank: \(merged) eindeutige Abrechnung(en) mit der ausgewählten Steuerbehandlung zusammengeführt; Herkunft umfasst jeweils beide Dateien.")
        }
        return output
    } catch {
        var failure = selection; failure.preview.errors.append(error.localizedDescription); return failure
    }
}

private func reconcileCommerzbankGross(_ transaction: inout Transaction) throws {
    guard let index = transaction.units.firstIndex(where: { $0.type == "GROSS_VALUE" }) else { return }
    let old = transaction.units[index]
    let charges = transaction.units.filter { $0.type == "TAX" || $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let expected = decimalValue(transaction.amount) + (transaction.type == "BUY" ? -charges : charges)
    guard expected != decimalValue(old.amount) else { return }
    guard let foreign = old.forexAmount, let currency = old.forexCurrency, let rate = old.exchangeRate else { throw PortfolioIOError.invalid("Commerzbank-Bruttoeinheit unvollständig") }
    // PP's first correction preserves the supplied foreign gross within Unit tolerance.
    // Reconstructing an unproven foreign amount is intentionally not supported here.
    let replacement = try buildGrossValueUnit(transaction: transaction, forexAmount: foreign, forexCurrency: currency, exchangeRate: rate)
    transaction.units.remove(at: index); transaction.units.append(replacement)
}
