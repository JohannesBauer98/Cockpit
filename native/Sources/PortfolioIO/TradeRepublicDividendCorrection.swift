// SPDX-License-Identifier: EPL-1.0
// Beleglayouts und Reihenfolge der Steuer-Units nach PP 0.90.0.
import Foundation
import PortfolioCore

public struct TradeRepublicDividendCorrectionPreview: Sendable {
    public enum Kind: Sendable { case cancellation, reclassification }

    public let kind: Kind
    public let original: Transaction
    public let replacement: Transaction?
    public let isin: String
    public let bookingDate: String
    fileprivate let evidence: TradeRepublicCorrectionEvidence
}

fileprivate struct TradeRepublicCorrectionEvidence: Sendable {
    let kind: TradeRepublicDividendCorrectionPreview.Kind
    let isin: String
    let shares: Decimal
    let exDate: String
    let bookingDate: String
    let currency: String
    let securityCurrency: String
    let net: Decimal
    let gross: Decimal
    let foreignGross: Decimal
    let units: [TransactionUnit]
}

/// Die Korrektur entsteht getrennt von der gewöhnlichen, rein additiven Importvorschau.
public func previewTradeRepublicDividendCorrection(
    _ raw: String, in document: PortfolioDocument, accountId: String
) throws -> TradeRepublicDividendCorrectionPreview? {
    guard let evidence = try trCorrectionEvidence(raw) else { return nil }
    return try trMatchCorrection(evidence, in: document, accountId: accountId)
}

/// Prüft die Zuordnung erneut und ersetzt oder entfernt genau die bestätigte Buchung.
public func applyTradeRepublicDividendCorrection(
    _ preview: TradeRepublicDividendCorrectionPreview, to document: PortfolioDocument
) throws -> PortfolioDocument {
    let current = try trMatchCorrection(preview.evidence, in: document, accountId: preview.original.ownerId)
    guard current.original == preview.original,
          current.replacement == preview.replacement,
          let index = document.transactions.firstIndex(where: { $0.id == preview.original.id })
    else { throw trError("Die ursprüngliche Buchung wurde seit der Vorschau geändert.") }
    var result = document
    if let replacement = current.replacement {
        result.transactions[index] = replacement
    } else {
        result.transactions.remove(at: index)
    }
    try validatePortfolioXMLMutation(result)
    return result
}

private func trMatchCorrection(
    _ evidence: TradeRepublicCorrectionEvidence, in document: PortfolioDocument, accountId: String
) throws -> TradeRepublicDividendCorrectionPreview {
    let accounts = document.accounts.filter { $0.id == accountId }
    guard accounts.count == 1, accounts[0].currency == evidence.currency else {
        throw trError("Wähle das ursprüngliche Verrechnungskonto in der Währung der Abrechnung.")
    }
    let securities = document.securities.filter { $0.isin?.uppercased() == evidence.isin }
    guard securities.count == 1, securities[0].currency == evidence.securityCurrency else {
        throw trError("Die ISIN und Währung sind keinem eindeutigen vorhandenen Wertpapier zugeordnet.")
    }
    let exDay = String(evidence.exDate.prefix(10))
    let bookingDay = String(evidence.bookingDate.prefix(10))
    let candidates = document.transactions.filter { transaction in
        guard transaction.type == "DIVIDENDS", transaction.ownerType == "account",
              transaction.ownerId == accountId, transaction.securityId == securities[0].id,
              transaction.currency == evidence.currency, decimalValue(transaction.shares) == evidence.shares,
              transaction.exDate.map({ String($0.prefix(10)) }) == exDay
        else { return false }
        let day = String(transaction.date.prefix(10))
        guard (try? importDate(day)) != nil else { return false }
        return evidence.kind == .reclassification ? day == bookingDay : (exDay...bookingDay).contains(day)
    }
    guard candidates.count == 1, let original = candidates.first else {
        throw trError("Es gibt keine eindeutige ursprüngliche Dividende mit passendem Ex-Tag, Wertpapier und Stückzahl im gewählten Konto.")
    }
    guard original.crossEntryId == nil,
          document.transactions.filter({ $0.id == original.id }).count == 1,
          !document.plans.contains(where: { $0.transactionIds.contains(original.id) })
    else { throw trError("Die ursprüngliche Dividende ist mit weiteren Buchungen verknüpft.") }

    let costUnits = original.units.filter { $0.type == "TAX" || $0.type == "FEE" }
    let grossUnits = original.units.filter { $0.type == "GROSS_VALUE" }
    let nativeGross = decimalValue(original.amount) + costUnits.reduce(Decimal.zero) {
        $0 + decimalValue($1.amount)
    }
    guard grossUnits.count <= 1, grossUnits.count + costUnits.count == original.units.count,
          decimalValue(original.amount) >= 0,
          costUnits.allSatisfy({ decimalValue($0.amount) >= 0 }), nativeGross == evidence.gross,
          original.units.allSatisfy({ $0.currency == evidence.currency })
    else { throw trError("Bruttobetrag oder Zusatzbeträge der ursprünglichen Dividende stimmen nicht überein.") }
    if evidence.currency != evidence.securityCurrency {
        guard let gross = grossUnits.first, let foreignAmount = gross.forexAmount,
              gross.forexCurrency == evidence.securityCurrency,
              decimalValue(foreignAmount) == evidence.foreignGross,
              decimalValue(gross.amount) == evidence.gross,
              let oldRate = gross.exchangeRate,
              let newRate = evidence.units.first(where: { $0.type == "GROSS_VALUE" })?.exchangeRate,
              decimalValue(oldRate) == decimalValue(newRate)
        else { throw trError("Fremdwährungsbrutto oder Wechselkurs der ursprünglichen Dividende stimmen nicht überein.") }
    } else if let gross = grossUnits.first {
        guard decimalValue(gross.amount) == nativeGross, gross.forexAmount == nil,
              gross.forexCurrency == nil, gross.exchangeRate == nil
        else { throw trError("Bruttobetrag der ursprünglichen Dividende ist widersprüchlich.") }
    }

    var replacement: Transaction?
    if evidence.kind == .reclassification {
        guard !costUnits.contains(where: { $0.type == "FEE" }) else {
            throw trError("Die ursprüngliche Dividende enthält Gebühren, die der Korrekturbeleg nicht bestätigt.")
        }
        guard decimalValue(original.amount) != evidence.net || !trSameCorrectionUnits(original.units, evidence.units)
        else { throw trError("Die ursprüngliche Dividende enthält bereits die korrigierten Beträge.") }
        var updated = original
        updated.amount = decimalString(evidence.net)
        updated.units = evidence.units
        replacement = updated
    } else {
        // Keine Buchung löschen, wenn das Storno nicht exakt ihre Gegenbewegung ist.
        guard decimalValue(original.amount) == evidence.net,
              trSameCorrectionUnits(costUnits, evidence.units.filter { $0.type != "GROSS_VALUE" })
        else { throw trError("Netto oder Steuerbeträge der ursprünglichen Dividende stimmen nicht mit dem Storno überein.") }
    }
    return TradeRepublicDividendCorrectionPreview(kind: evidence.kind, original: original,
        replacement: replacement, isin: evidence.isin, bookingDate: evidence.bookingDate, evidence: evidence)
}

private func trSameCorrectionUnits(_ lhs: [TransactionUnit], _ rhs: [TransactionUnit]) -> Bool {
    func signature(_ unit: TransactionUnit) -> [String] {
        [unit.type, unit.currency, decimalString(decimalValue(unit.amount)), unit.forexCurrency ?? "",
         unit.forexAmount.map { decimalString(decimalValue($0)) } ?? "",
         unit.exchangeRate.map { decimalString(decimalValue($0)) } ?? ""]
    }
    let left = lhs.map(signature).sorted { $0.lexicographicallyPrecedes($1) }
    let right = rhs.map(signature).sorted { $0.lexicographicallyPrecedes($1) }
    return left == right
}

private func trCorrectionEvidence(_ raw: String) throws -> TradeRepublicCorrectionEvidence? {
    let text = trText(raw)
    let cancellation = trContains(text, "^(?:STORNO DIVIDENDE|STORNIERUNG DER DIVIDENDE)$")
    let reclassification = trContains(text, "^REKLASSIFI(?:ZIERUNG|ERZUNG) US-DIVIDENDE$")
    guard cancellation || reclassification else { return nil }
    guard cancellation != reclassification,
          trContains(text, "^TRADE REPUBLIC BANK GMBH +(?:BRUNNENSTRASSE|KASTANIENALLEE) ")
    else { throw trError("Absender oder Titel der Dividendenkorrektur ist nicht eindeutig.") }

    let exRow = try trOne(text, cancellation
        ? "^(?:Storno der Dividende mit dem Ex-Tag |Dividende mit Ex-Datum ?)(" + pdfDay + ")\\.$"
        : "^.*früheren Dividende vom (" + pdfDay + ") \\(ursprüngliches Ex-$", "Ex-Tag")
    let exDate = try importDate(exRow[1])
    let booking = try trSettlement(text)
    guard booking.date >= exDate else { throw trError("Das Wertstellungsdatum liegt vor dem Ex-Tag.") }
    let currency = booking.currency
    let bookedNet = try trDecimal(booking.rawAmount, locale: trLocale(booking.rawAmount))
    guard cancellation ? bookedNet < 0 : bookedNet > 0 else {
        throw trError("Das Vorzeichen der Kontobuchung passt nicht zur Dividendenkorrektur.")
    }
    let net = abs(bookedNet)
    let sections = try trOne(text, "^POSITION ANZAHL (?:ERTR.GNIS|ERTRAG|KURS) BETRAG\\n([\\s\\S]+?)\\nABRECHNUNG\\nPOSITION BETRAG\\n([\\s\\S]+?)\\nBUCHUNG$", "Abrechnungspositionen")
    let position = sections[1]
    let billing = sections[2]
    let amount = "(" + trNumber + ")"
    let iso = "(" + trISINPattern + ")"
    let code = "([A-Z]{3})"
    let sourceGross = try trOne(position, "^GESAMT " + amount + " " + code + "$", "Bruttodividende")
    let foreignGross = try trDecimal(sourceGross[1], locale: trLocale(sourceGross[1]))
    let securityCurrency = try importCurrency(sourceGross[2])

    let isin: String
    let rawShares: String
    let positionGross: String
    let positionCurrency: String
    if let legacy = regexFirst(position, "^.+? " + amount + " Stk\\. " + trNumber + " " + code + " " + amount + " \\2\\n.+\\nISIN: " + iso + "\\nGESAMT ", options: .anchorsMatchLines) {
        (isin, rawShares, positionGross, positionCurrency) = (legacy[4], legacy[1], legacy[3], legacy[2])
    } else if let modern = regexFirst(position, "^.+? " + amount + " " + code + "\\n" + iso + " " + amount + " Stücke " + trNumber + " \\2\\nGESAMT ", options: .anchorsMatchLines) {
        (isin, rawShares, positionGross, positionCurrency) = (modern[3], modern[4], modern[1], modern[2])
    } else {
        let split = try trOne(position, "^.+? " + amount + " " + code + "\\n" + amount + " Stücke " + trNumber + " \\2\\n" + iso + "\\nGESAMT ", "Wertpapierposition")
        (isin, rawShares, positionGross, positionCurrency) = (split[4], split[3], split[1], split[2])
    }
    let shares = try trDecimal(rawShares, locale: trLocale(rawShares), precision: 8)
    guard shares > 0, foreignGross > 0, positionCurrency == securityCurrency,
          try trDecimal(positionGross, locale: trLocale(positionGross)) == foreignGross
    else { throw trError("Stückzahl und Bruttodividende sind nicht eindeutig belegt.") }

    let billedNet = try trOne(billing, "^GESAMT " + amount + " " + code + "$", "Abrechnungsnetto")
    guard billedNet[2] == currency,
          try trDecimal(billedNet[1], locale: trLocale(billedNet[1])) == bookedNet
    else { throw trError("Abrechnungsnetto und Kontobuchung stimmen nicht überein.") }
    let money = try trCorrectionUnits(billing, currency: currency, securityCurrency: securityCurrency,
        foreignGross: foreignGross, net: net, cancellation: cancellation)
    if reclassification {
        let totalTax = try trOne(text, "^GESAMTE STEUERN " + amount + " " + code + "$", "Steuersumme")
        guard totalTax[2] == currency,
              try trDecimal(totalTax[1], locale: trLocale(totalTax[1])) == money.gross - net
        else { throw trError("Die Steuersumme des Korrekturbelegs stimmt nicht mit der Abrechnung überein.") }
    }
    return TradeRepublicCorrectionEvidence(kind: cancellation ? .cancellation : .reclassification,
        isin: isin, shares: shares, exDate: exDate, bookingDate: booking.date,
        currency: currency, securityCurrency: securityCurrency, net: net,
        gross: money.gross, foreignGross: foreignGross, units: money.units)
}

private func trCorrectionUnits(
    _ billing: String, currency: String, securityCurrency: String, foreignGross: Decimal,
    net: Decimal, cancellation: Bool
) throws -> (gross: Decimal, units: [TransactionUnit]) {
    let fx = currency != securityCurrency
    let code = cancellation ? currency + "/" + securityCurrency : securityCurrency + "/" + currency
    let factor: Decimal
    if fx {
        let exchange = try trOne(billing, "^Zwischensumme (" + trNumber + ") " + code + " " + trNumber + " " + currency + "$", "Wechselkurs")
        factor = try trDecimal(exchange[1], locale: trLocale(exchange[1]), precision: 10)
        guard factor > 0 else { throw trError("Der Wechselkurs muss positiv sein.") }
    } else {
        factor = 1
    }
    let rate = 1 / factor
    let rateFloor = rounded(rate, scale: 10, mode: .down)
    let half = Decimal(sign: .plus, exponent: -11, significand: 5)
    let rateText = decimalString(rate - rateFloor > half ? rateFloor + 2 * half : rateFloor)
    let taxes = [
        ("Quellensteuer (?:DE für US-Emittent|für US-Emittent(?:en)?)", securityCurrency),
        ("Kapitalertrags?steuer", currency), ("Solidaritätszuschlag", currency), ("Kirchensteuer", currency),
    ]
    var taxUnits: [TransactionUnit] = []
    var foreignTaxes = Decimal.zero
    var domesticTaxes = Decimal.zero
    var convertedForeignTaxes = Decimal.zero
    var consumed: Set<String> = []
    for (label, unitCurrency) in taxes {
        let hasRepeatedRate = fx && unitCurrency == currency && !cancellation
        let prefixedRate = hasRepeatedRate ? " (" + trNumber + ") " + code : ""
        let rows = regexMatches(billing, "^" + label + prefixedRate + " (" + trNumber + ") " + unitCurrency + "$", options: .anchorsMatchLines)
        guard rows.count <= 1 else { throw trError("Die Abrechnung enthält wiederholte Steuerpositionen.") }
        guard let row = rows.first else { continue }
        consumed.insert(row[0])
        if hasRepeatedRate, try trDecimal(row[1], locale: trLocale(row[1]), precision: 10) != factor {
            throw trError("Die Steuerposition enthält einen abweichenden Wechselkurs.")
        }
        let rawAmount = row[hasRepeatedRate ? 2 : 1]
        let signed = try trDecimal(rawAmount, locale: trLocale(rawAmount))
        guard cancellation ? signed > 0 : signed < 0 else {
            throw trError("Steuerbelastung und Steuererstattung sind nicht eindeutig getrennt.")
        }
        let amount = abs(signed)
        if unitCurrency != currency {
            foreignTaxes += amount
            let converted = rounded(amount / factor)
            convertedForeignTaxes += converted
            taxUnits.append(TransactionUnit(type: "TAX", amount: decimalString(converted),
                currency: currency, forexAmount: decimalString(amount), forexCurrency: unitCurrency,
                exchangeRate: rateText))
        } else {
            domesticTaxes += amount
            taxUnits.append(TransactionUnit(type: "TAX", amount: decimalString(amount), currency: currency))
        }
    }
    let subtotalPattern = "^Zwischensumme (" + trNumber + ") " + securityCurrency + "$"
    let subtotal = try trOne(billing, subtotalPattern, "Zwischensumme")
    consumed.insert(subtotal[0])
    let signedSubtotal = try trDecimal(subtotal[1], locale: trLocale(subtotal[1]))
    let expectedSubtotal = foreignGross - foreignTaxes
    guard signedSubtotal == (cancellation ? -expectedSubtotal : expectedSubtotal) else {
        throw trError("Die Fremdwährungssumme stimmt nicht mit den ausgewiesenen Steuern überein.")
    }
    if fx {
        let converted = try trOne(billing, "^Zwischensumme " + trNumber + " " + code + " (" + trNumber + ") " + currency + "$", "umgerechnete Zwischensumme")
        consumed.insert(converted[0])
        let signedConverted = try trDecimal(converted[1], locale: trLocale(converted[1]))
        let expectedConverted = rounded(foreignGross / factor) - convertedForeignTaxes
        guard signedConverted == (cancellation ? -expectedConverted : expectedConverted),
              abs(signedConverted) - domesticTaxes == net
        else { throw trError("Die umgerechnete Zwischensumme stimmt nicht mit dem Netto überein.") }
    } else if abs(signedSubtotal) - domesticTaxes != net {
        throw trError("Die Zwischensumme stimmt nicht mit dem Netto überein.")
    }
    let unrecognized = billing.split(separator: "\n").map(String.init).filter {
        !consumed.contains($0) && !$0.hasPrefix("GESAMT ")
    }
    guard unrecognized.isEmpty else {
        throw trError("Die Korrektur enthält zusätzliche nicht zuordenbare Steuer- oder Gebührenpositionen. Prüfe sie mit der ursprünglichen Abrechnung und dem Kontoauszug.")
    }
    let gross = net + taxUnits.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross == rounded(foreignGross / factor) else {
        throw trError("Brutto, Steuern und Netto der Korrektur stimmen nicht überein.")
    }
    var units: [TransactionUnit] = []
    if fx {
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross),
            currency: currency, forexAmount: decimalString(foreignGross),
            forexCurrency: securityCurrency, exchangeRate: rateText))
    }
    units += taxUnits
    return (gross, units)
}
