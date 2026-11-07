import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Distributions based on KeytradeBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

func parseKeytradeDividend(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let header = try keytradeOptional(lines, "^(?:Betrag|Montant): (\(keytradeMoney)) ([A-Z]{3})$", "Abrechnungsübersicht")
    let name: String
    let isin: String
    let shares: Decimal
    let price: Decimal
    let currency: String
    if header != nil {
        let position = try keytradeField(lines,
            "^(\(keytradeNumber)) (.+) NR [0-9]+ (\(keytradeNumber)) ([A-Z]{3})$", "Wertpapier und Stückzahl").fields
        name = position[2]
        shares = try keytradeDecimal(position[1], precision: 8)
        price = try keytradeDecimal(position[3], precision: 8)
        currency = position[4]
        isin = try keytradeField(lines,
            "^(?:Wertschriftenkonto|Compte-titres):.+ (?:Wertpapier|Titre):[0-9]+/(\(keytradeISIN)) .+$",
            "ISIN").fields[1]
    } else {
        let position = try keytradeField(lines,
            "^(?:CREDIT|BETALING) COUPON NR [0-9]+ *: (\(keytradeNumber)) (.+) \\((\(keytradeISIN))\\) (?:à|aan)(?: (\(keytradeNumber)) ([A-Z]{3})(?: A)?)?$",
            "Wertpapier und Stückzahl")
        name = position.fields[2]
        isin = position.fields[3]
        shares = try keytradeDecimal(position.fields[1], precision: 8)
        if position.fields[4].isEmpty {
            guard lines.indices.contains(position.index + 1),
                let quoted = regexFirst(lines[position.index + 1], "^(\(keytradeNumber)) ([A-Z]{3})$")
            else { throw keytradeError("Der Ertrag je Stück ist nicht eindeutig ausgewiesen.") }
            price = try keytradeDecimal(quoted[1], precision: 8)
            currency = quoted[2]
        } else {
            price = try keytradeDecimal(position.fields[4], precision: 8)
            currency = position.fields[5]
        }
    }

    let gross = try keytradeField(lines,
        "^(?:Bruttobetrag|Montant brut|Brutobedrag) (?:\\+ )?(\(keytradeMoney)) ([A-Z]{3})$", "Bruttoausschüttung").fields
    let unroundedGross = shares * price
    let grossAmount = try keytradeDecimal(gross[1])
    guard shares > 0, price > 0, gross[2] == currency, rounded(unroundedGross) == grossAmount else {
        throw keytradeError("Stückzahl, Ertrag je Stück und Bruttoausschüttung stimmen nicht überein.")
    }
    let inlineNet = try keytradeOptional(lines,
        "^(?:Nettoguthaben|Net CREDIT|Netto credit) (\(keytradeMoney)) ([A-Z]{3})(?: (?:Datum|Date) +(\(keytradeDay)))?$",
        "Nettoausschüttung")
    let splitNet = lines.firstIndex(of: "Net CREDIT")
    let net: [String]
    if let inlineNet {
        guard splitNet == nil else { throw keytradeError("Die Nettoausschüttung ist mehrdeutig.") }
        net = inlineNet
    } else if let splitNet {
        let rows = Array(lines.dropFirst(splitNet + 1).prefix { !$0.hasPrefix("Keytrade Bank") })
        let field = try keytradeField(rows, "^(\(keytradeMoney)) ([A-Z]{3})$", "Nettoausschüttung").fields
        net = field + [""]
    } else {
        throw keytradeError("Die Nettoausschüttung fehlt.")
    }
    let amount = try keytradeDecimal(net[1])
    guard net[2] == currency, amount > 0 else { throw keytradeError("Die Gutschrift ist nicht in Abrechnungswährung ausgewiesen.") }
    let standaloneDate = try keytradeOptional(lines,
        "^(?:Date valeur|Valuta datum): (\(keytradeDay))(?: C)?$", "Wertstellung")
    guard let bookingDate = net[3].isEmpty ? standaloneDate?[1] : net[3],
        standaloneDate == nil || net[3].isEmpty || net[3] == standaloneDate?[1]
    else { throw keytradeError("Die Wertstellung der Gutschrift fehlt oder ist mehrdeutig.") }
    let date = try keytradeDate(bookingDate)
    let note = try keytradeField(lines,
        #"(?:^| )((?:Belegnr\.|Nr\. Quit\.|Ref\. nummer|Numéro de réf\.) *: .+)$"#, "Belegreferenz").fields[1]

    let taxNumber = keytradeNumber
    let sourceTax = try keytradeOptional(lines,
        "^(?:Verrechnungssteuer|Impôt à la source|Bronheffing) (\(taxNumber)) ?% (?:- )?(\(keytradeMoney)) ([A-Z]{3})$",
        "Quellensteuer")
    let localTax = try keytradeOptional(lines,
        "^(?:Précompte mobilier belge|Belgische roerende voorheffing) (\(taxNumber))% - (\(keytradeMoney)) ([A-Z]{3})$",
        "Belgischer Steuerabzug")
    let splitLocalTax = lines.firstIndex(of: "Précompte mobilier belge")
    var tax = localTax
    if let splitLocalTax {
        guard localTax == nil, let splitNet, splitLocalTax < splitNet else {
            throw keytradeError("Der belgische Steuerabzug ist nicht eindeutig abgegrenzt.")
        }
        let rows = Array(lines.dropFirst(splitNet + 1).prefix { !$0.hasPrefix("Keytrade Bank") })
        tax = try keytradeField(rows, "^L (\(taxNumber))% - (\(keytradeMoney)) ([A-Z]{3})$", "Belgischer Steuerabzug").fields
    }
    var units: [TransactionUnit] = []
    var taxable = grossAmount
    if let sourceTax {
        let percent = try keytradeDecimal(sourceTax[1], precision: 8)
        let actual = try keytradeDecimal(sourceTax[2])
        guard sourceTax[3] == currency, percent > 0, percent <= 100,
            abs(rounded(unroundedGross * percent / 100) - actual) <= Decimal(string: "0.01")!
        else { throw keytradeError("Die Quellensteuer passt nicht zur Bruttoausschüttung.") }
        taxable -= actual
        units.append(keytradeUnit("TAX", actual, currency))
    }

    if let tax {
        let percent = try keytradeDecimal(tax[1], precision: 8)
        let actual = try keytradeDecimal(tax[2])
        guard percent > 0, percent <= 100 else { throw keytradeError("Der Steuersatz ist ungültig.") }
        if tax[3] == currency {
            guard rounded(taxable * percent / 100) == actual else {
                throw keytradeError("Der belgische Steuerabzug passt nicht zur Bemessungsgrundlage.")
            }
            taxable -= actual
            units.append(keytradeUnit("TAX", actual, currency))
        } else {
            guard currency == "USD", tax[3] == "EUR", let sourceTax else {
                throw keytradeError("Die Steuerwährung lässt sich nicht zuordnen.")
            }
            let fx = try keytradeField(lines,
                "^Wisselkoers (\(taxNumber)) \\+ (\(keytradeMoney)) USD \\+ (\(keytradeMoney)) EUR$",
                "Bemessungsgrundlage und Devisenkurs").fields
            let quote = try keytradeRate(fx[1])
            let foreign = try keytradeDecimal(fx[2])
            let converted = try keytradeDecimal(fx[3])
            let sourcePercent = try keytradeDecimal(sourceTax[1], precision: 8)
            let basis = try keytradeField(lines, "^Belastbare basis \\+ (\(keytradeMoney)) EUR$", "Steuerbasis").fields
            guard try keytradeDecimal(basis[1]) == converted,
                rounded(unroundedGross * (1 - sourcePercent / 100)) == foreign,
                rounded(foreign / quote) == converted, rounded(converted * percent / 100) == actual
            else { throw keytradeError("Quellensteuer und EUR-Bemessungsgrundlage stimmen nicht überein.") }
            let retained = rounded(actual * quote)
            taxable = foreign - retained
            units.append(keytradeUnit("TAX", retained, currency))
        }
    }

    if let header {
        let overview = try keytradeDecimal(header[1])
        if header[2] == currency {
            guard overview == amount else { throw keytradeError("Übersicht und Nettogutschrift stimmen nicht überein.") }
        } else {
            let fx = try keytradeField(lines, "^Wechselkurs (\(taxNumber)) (\(keytradeMoney)) EUR$", "Informationskurs").fields
            let quote = try keytradeRate(fx[1])
            guard header[2] == "EUR", currency == "USD", rounded(amount / quote) == overview,
                try keytradeDecimal(fx[2]) == overview
            else { throw keytradeError("Der angegebene EUR-Gegenwert der Gutschrift ist nicht nachvollziehbar.") }
        }
    }
    guard taxable == amount else {
        throw keytradeError("Bruttoausschüttung, Steuern und Gutschrift stimmen nicht überein.")
    }
    try keytradeAppend(&result, context, type: "DIVIDENDS", date: date, amount: amount, shares: shares,
        name: name, isin: isin, currency: currency, units: units, note: note)
}
