import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Dividends and custody fees from UBS Switzerland AG.
import Foundation
import PortfolioCore

func parseUBSDividend(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let settlement = try ubsSettlement(text, buy: false, uppercase: true)
    let title = try ubsOne(text, "^STUECKZAHL VALOR ([A-Z0-9]{5,9}) ISIN (\(ubsISIN)) ANSATZ$", "Valor und ISIN")
    let shares = try ubsOne(text, "^(\(ubsNumber)) (.+) BRUTTO$", "Ausschüttungsposition")
    let totals = try ubsOne(text, "^BRUTTO ([A-Z]{3}) (\(ubsNumber))$", "Bruttodividende")
    let currency = totals[1]
    let gross = try ubsDecimal(totals[2])
    let grossPerShare = try ubsOne(text, "^\(currency) (\(ubsNumber))$", "Dividende je Stück")[1]
    let quantity = try ubsPositiveShares(shares[1])
    guard try abs(rounded(ubsDecimal(grossPerShare, precision: 8) * decimalValue(quantity)) - gross) <= ubsCent else {
        throw ubsInvalid("Ausschüttung je Stück und Bruttodividende stimmen nicht überein.")
    }
    let tail = #"^(?:(.+?) )?\(([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?)\)$"#
    let inline = regexFirst(shares[2], tail)
    let separate = try ubsOptional(text, #"^\(([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?)\)$"#, "Börsenkürzel")
    guard (inline != nil) != (separate != nil) else { throw ubsInvalid("Börsenkürzel fehlt oder ist mehrdeutig.") }
    let position = UBSBankPosition(
        name: inline?[1] ?? shares[2], isin: title[2], valor: title[1], currency: currency,
        ticker: inline?[2] ?? separate?[1], shares: quantity)
    let foreign: UBSBankRate?
    if settlement.currency != currency {
        let row = try ubsOne(
            text, "^UMRECHNUNGSKURS \(currency)/\(settlement.currency) (\(ubsNumber))$", "Devisenkurs")
        let rate = try ubsDecimal(row[1], precision: 10)
        guard rate > 0 else { throw ubsInvalid("Devisenkurs muss positiv sein.") }
        foreign = UBSBankRate(currency: settlement.currency, foreignCurrency: currency,
                              displayedRate: rate, originalRate: rate)
    } else {
        foreign = nil
    }
    var units = try ubsCharges(text, currency: settlement.currency, foreign: foreign, negative: true)
    let total = try ubsOne(text, "^TOTAL \(currency) (\(ubsNumber))$", "Nettodividende vor Devisenumrechnung")
    let net = try ubsDecimal(total[1])
    let foreignTaxes = foreign == nil ? ubsChargesTotal(units)
        : units.compactMap(\.forexAmount).reduce(Decimal.zero) { $0 + decimalValue($1) }
    guard gross - foreignTaxes == net, rounded(net * (foreign?.displayedRate ?? 1)) == settlement.amount else {
        throw ubsInvalid("Steuern, Devisenkurs und Nettogutschrift widersprechen einander.")
    }
    if let foreign {
        let expectedGross = settlement.amount + ubsChargesTotal(units)
        guard abs(rounded(gross * foreign.displayedRate) - expectedGross) <= ubsCent else {
            throw ubsInvalid("Fremdwährungsbrutto widerspricht dem Abrechnungsbetrag.")
        }
        units.insert(foreign.unit(type: "GROSS_VALUE", foreignAmount: gross, amount: expectedGross), at: 0)
    }
    let ex = try ubsOptional(text, "^VERFALL \(ubsDay) EX-TAG (\(ubsDay))(?: .*)?$", "Ex-Tag")?[1]
    let date = try importDate(settlement.day)
    let exDate = try ex.map { try importDate($0) }
    if let exDate, exDate > date { throw ubsInvalid("Ex-Tag liegt nach der Dividendenzahlung.") }
    var note = try ubsOrderNote(text)
    if let margin = try ubsOptional(
        text, "^FX-Marge von \(settlement.currency) (\(ubsNumber)) inbegriffen.*$", "FX-Marge")
    {
        note = [note, "FX-Marge: \(margin[1]) \(settlement.currency)"].compactMap { $0 }.joined(separator: " | ")
    }
    let security = try position.security(
        context: context, result: &result, compatibleCurrency: settlement.currency)
    let effective = ubsUnitsForSecurity(units, securityCurrency: security.currency, accountCurrency: settlement.currency)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(settlement.amount),
        currency: settlement.currency, shares: position.shares, securityID: security.id, units: effective, note: note)
    result.transactions[result.transactions.count - 1].exDate = exDate
}

func parseUBSDepotFee(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let period = try ubsOne(text, "^Abrechnung vom (\(ubsDay)) - (\(ubsDay))$", "Gebührenzeitraum")
    let columns = try ubsOne(text, #"^Position Basis Preis p\.a\. Betrag \(([A-Z]{3})\)$"#, "Gebührenwährung")
    let currency = columns[1]
    let gross = try ubsOne(text, "^Bruttopreis (\(ubsNumber))$", "Bruttogebühr")[1]
    let subtotal = try ubsOne(text, "^Totalpreis Depotführung (\(ubsNumber))$", "Gebührenzwischensumme")[1]
    let tax = try ubsOne(
        text, "^Mehrwertsteuer (\(ubsNumber)) \(currency) (\(ubsNumber)) % (\(ubsNumber))$",
        "Mehrwertsteuer")
    let total = try ubsOne(text, "^Depotführungspreis inkl\\. Steuern (\(ubsNumber))$", "Depotgebühr")[1]
    let booked = try ubsOne(text, #"^Zu Lasten Konto .* Valuta ([0-9]{1,2})\. ([A-Za-zäöüÄÖÜ]+) ([0-9]{4})$"#, "Valuta")
    let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli",
                  "August", "September", "Oktober", "November", "Dezember"]
    guard let month = months.firstIndex(of: booked[2]), let day = Int(booked[1]) else {
        throw ubsInvalid("Valuta der Depotgebühr ist ungültig.")
    }
    let date = try importDate(String(format: "%@-%02d-%02d", booked[3], month + 1, day))
    let start = try importDate(period[1])
    let end = try importDate(period[2])
    let fee = try ubsDecimal(gross)
    let amount = try ubsDecimal(total)
    let vat = try ubsDecimal(tax[3])
    guard start <= end, amount > 0, try ubsDecimal(subtotal) == fee, try ubsDecimal(tax[1]) == fee,
          try rounded(fee * ubsDecimal(tax[2]) / 100) == vat, fee + vat == amount else {
        throw ubsInvalid("Gebührenzeitraum, Zwischensumme oder Mehrwertsteuer ist widersprüchlich.")
    }
    try appendImportTransaction(
        &result, context, type: "FEES", date: date, amount: decimalString(amount), currency: currency,
        note: "Abrechnung \(period[1]) - \(period[2])")
}
