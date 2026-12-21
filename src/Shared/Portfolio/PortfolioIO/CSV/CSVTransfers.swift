import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// Explicit transfer destinations; both objects must belong to the current document.
public enum CSVTransferTargets: Sendable {
    case accounts(primary: Account, secondary: Account)
    case portfolios(primary: Portfolio, secondary: Portfolio)
}

func appendCSVTransfer(_ result: inout ImportPreview, context: ImportContext,
                       securityIndex: inout ImportSecurityIndex,
                       targets: CSVTransferTargets?, type: String, date: String, amount: String,
                       currency: String, shares: String, name: String, isin: String, ticker: String,
                       note: String, hasCostFields: Bool, gross: String, grossCurrency: String,
                       exchangeRate: String, locale: String, ownerName: String,
                       primaryAccountName: String, secondaryAccountName: String,
                       primaryPortfolioName: String, secondaryPortfolioName: String) throws {
    guard let targets else { throw PortfolioIOError.invalid("Übertrag benötigt zwei ausdrücklich ausgewählte Ziele") }
    let hasFX = [gross, grossCurrency, exchangeRate].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    let hasSecurity = !name.isEmpty || !isin.isEmpty || !ticker.isEmpty
    func validateName(_ raw: String, _ expected: String) throws {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty && name != expected { throw PortfolioIOError.invalid("CSV-Zielname \(name) stimmt nicht mit \(expected) überein") }
    }
    if hasCostFields { result.warnings.append("Gebühren und Steuern des Übertrags werden wie in PP nicht übernommen.") }
    let cross = UUID().uuidString.lowercased()
    switch targets {
    case let .accounts(primary, secondary):
        guard !primary.id.isEmpty, !secondary.id.isEmpty, primary.id != secondary.id,
              primary.id == context.accountId else { throw PortfolioIOError.invalid("Kontoübertrag benötigt zwei verschiedene Konten und das ausgewählte Primärkonto") }
        if let expectedCurrency = context.accountCurrency, expectedCurrency != primary.currency { throw PortfolioIOError.invalid("Primärkonto und Kontext haben unterschiedliche Währungen") }
        try validateName(ownerName, primary.name)
        try validateName(primaryAccountName, primary.name)
        try validateName(secondaryAccountName, secondary.name)
        guard primaryPortfolioName.isEmpty && secondaryPortfolioName.isEmpty else { throw PortfolioIOError.invalid("Depotnamen sind bei Kontoüberträgen nicht zugeordnet") }
        if hasSecurity { result.warnings.append("Wertpapierfelder des Kontoübertrags werden wie in PP nicht übernommen.") }
        if decimalValue(shares) != 0 { result.warnings.append("Stückzahl des Kontoübertrags wird wie in PP nicht übernommen.") }
        let source = type == "TRANSFER_OUT" ? primary : secondary
        let target = type == "TRANSFER_OUT" ? secondary : primary
        guard source.currency == currency else { throw PortfolioIOError.invalid("CSV-Buchungswährung stimmt nicht mit dem Quellkonto überein") }
        var sourceUnits: [TransactionUnit] = []
        var targetAmount = amount
        if hasFX {
            let fields = [gross, grossCurrency, exchangeRate].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard fields.allSatisfy({ !$0.isEmpty }), csvFXCurrencies.contains(currency), csvFXCurrencies.contains(fields[1]), fields[1] != currency else { throw PortfolioIOError.invalid("Konto-FX benötigt Bruttobetrag, andere Bruttowährung und Wechselkurs") }
            let foreign = try importNumber(fields[0], locale: locale, precision: 2)
            let rate = try importNumber(fields[2], locale: locale, precision: 12)
            let f = decimalValue(foreign), r = decimalValue(rate)
            guard f > 0, f <= 10_000_000_000, r >= Decimal(string: "0.000001")!, r <= 1_000_000 else { throw PortfolioIOError.invalid("Konto-FX liegt außerhalb der geprüften Grenzen") }
            let product = f * 100 * r
            guard product <= 1_000_000_000_000, let value = Double(decimalString(product)), value.isFinite else { throw PortfolioIOError.invalid("Konto-FX-Betrag ist zu groß") }
            let converted = Decimal(Int64(value.rounded(.toNearestOrAwayFromZero))) / 100
            guard converted > 0, converted == decimalValue(amount) else { throw PortfolioIOError.invalid("CSV-Betrag widerspricht dem umgerechneten Fremdwährungsbrutto") }
            guard target.currency == fields[1] else { throw PortfolioIOError.invalid("Bruttowährung stimmt nicht mit dem Zielkonto überein") }
            targetAmount = foreign
            sourceUnits = [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(converted), currency: currency, forexAmount: foreign, forexCurrency: fields[1], exchangeRate: rate)]
        } else if target.currency != currency { throw PortfolioIOError.invalid("Kontoübertrag zwischen Währungen benötigt belegtes Fremdwährungsbrutto und Wechselkurs") }
        let sourceTransaction = Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: source.id, type: "TRANSFER_OUT", date: date, amount: amount, currency: currency, shares: "0", note: note.isEmpty ? nil : note, crossEntryId: cross, units: sourceUnits)
        let targetTransaction = Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: target.id, type: "TRANSFER_IN", date: date, amount: targetAmount, currency: target.currency, shares: "0", note: note.isEmpty ? nil : note, crossEntryId: cross)
        result.transactions += [sourceTransaction, targetTransaction]
    case let .portfolios(primary, secondary):
        guard !primary.id.isEmpty, !secondary.id.isEmpty, primary.id != secondary.id,
              primary.id == context.portfolioId else { throw PortfolioIOError.invalid("Depotübertrag benötigt zwei verschiedene Depots und das ausgewählte Primärdepot") }
        try validateName(ownerName, primary.name)
        try validateName(primaryPortfolioName, primary.name)
        try validateName(secondaryPortfolioName, secondary.name)
        guard primaryAccountName.isEmpty && secondaryAccountName.isEmpty else { throw PortfolioIOError.invalid("Kontonamen sind bei Depotüberträgen nicht zugeordnet") }
        guard hasSecurity, decimalValue(shares) > 0 else { throw PortfolioIOError.invalid("Depotübertrag benötigt Wertpapier und positive Stückzahl") }
        let grossCode = grossCurrency.trimmingCharacters(in: .whitespacesAndNewlines)
        if !grossCode.isEmpty && !csvFXCurrencies.contains(grossCode) { throw PortfolioIOError.invalid("Unbekannte Bruttowährung des Depotübertrags") }
        if !gross.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { _ = try importNumber(gross, locale: locale, precision: 2) }
        if !exchangeRate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { _ = try importNumber(exchangeRate, locale: locale, precision: 12) }
        let security = try importSecurity(&result, context, name: name, isin: isin, ticker: ticker, currency: grossCode.isEmpty ? currency : grossCode, index: &securityIndex)
        if hasFX { result.warnings.append("Bruttobetrag und Wechselkurs des Depotübertrags werden wie in PP nicht als Einheiten übernommen; die Bruttowährung wird bei neuen Wertpapieren berücksichtigt.") }
        if type == "TRANSFER_IN" { result.warnings.append("PP überträgt auch bei TRANSFER_IN vom ausgewählten Primärdepot zum Gegendepot.") }
        let sourceTransaction = Transaction(id: UUID().uuidString.lowercased(), ownerType: "portfolio", ownerId: primary.id, type: "TRANSFER_OUT", date: date, amount: amount, currency: currency, shares: shares, securityId: security.id, note: note.isEmpty ? nil : note, crossEntryId: cross)
        let targetTransaction = Transaction(id: UUID().uuidString.lowercased(), ownerType: "portfolio", ownerId: secondary.id, type: "TRANSFER_IN", date: date, amount: amount, currency: currency, shares: shares, securityId: security.id, note: note.isEmpty ? nil : note, crossEntryId: cross)
        result.transactions += [sourceTransaction, targetTransaction]
    }
}
