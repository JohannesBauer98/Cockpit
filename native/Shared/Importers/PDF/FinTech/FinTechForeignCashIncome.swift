import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechForeignCashIncome(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let body = finTechBody(text)
    let positions = regexMatches(body, "^Nr\\. *[0-9]+ (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\)$", options: .anchorsMatchLines)
    let quantities = regexMatches(body, "^St\\.[: ]+(\(pdfNumber)) (?:Bruttodividende|Bruttoaussch.ttung)$", options: .anchorsMatchLines)
    let prices = regexMatches(body, "^pro Stück[: ]+(\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    let dates = regexMatches(body, "^Valuta[: ]+(\(pdfDay))(?: |$)", options: .anchorsMatchLines)
    let exDates = regexMatches(body, "^Extag[: ]+(\(pdfDay))(?: |$)", options: .anchorsMatchLines)
    guard positions.count == 1, quantities.count == 1, prices.count == 1, dates.count == 1, exDates.count == 1,
          let gross = try finTechMoney(text, label: "(?:Bruttodividende|Bruttoaussch.ttung)"),
          let net = try finTechMoney(text, label: "Endbetrag"),
          let tax = try finTechMoney(text, label: "\\*+ *Einbeh\\. Steuer"), tax.currency == "EUR",
          ["USD", "CHF"].contains(net.currency), gross.currency == net.currency, prices[0][2] == gross.currency else {
        throw PortfolioIOError.invalid("Flatex: the foreign cash dividend needs one position, consistent gross currency and an EUR tax field.")
    }
    let shares = try importNumber(quantities[0][1], locale: "de")
    let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 10))
    guard decimalValue(shares) > 0, decimalValue(shares) <= 10_000_000_000, price > 0, price <= 10_000_000_000,
          decimalValue(net.amount) > 0, decimalValue(net.amount) <= 10_000_000_000,
          decimalValue(tax.amount) >= 0,
          rounded(decimalValue(shares) * price) == decimalValue(gross.amount) else {
        throw PortfolioIOError.invalid("Flatex: the foreign dividend quantity, per-unit amount or cash direction contradicts its gross.")
    }
    let taxComponents = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try finTechMoney(text, label: $0, required: false)
    }
    guard taxComponents.count == 3,
          taxComponents.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) >= 0 }),
          taxComponents.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount) else {
        throw PortfolioIOError.invalid("Flatex: the EUR dividend tax components do not reconcile with its tax total.")
    }
    let withholding = try finTechMoney(text, label: "Gez\\. (?:Quellenst\\.|Quellensteuer)", required: false)
    let fee = try finTechMoney(text, label: "Gesamtgebühr", required: false)
    guard [withholding, fee].compactMap({ $0 }).allSatisfy({ $0.currency == net.currency && decimalValue($0.amount) >= 0 }) else {
        throw PortfolioIOError.invalid("Flatex: the foreign dividend withholding and fees need the cash currency.")
    }
    let rates = regexMatches(text, "(?:^| )Devisenkurs[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
    guard rates.count <= 1, regexMatches(text, "Devisenkurs[: ]").count == rates.count else {
        throw PortfolioIOError.invalid("Flatex: the foreign cash dividend has an ambiguous exchange rate.")
    }
    let fx = try rates.first.map { try FinTechFX($0[1]) }
    let residual = decimalValue(gross.amount) - decimalValue(net.amount)
        - decimalValue(withholding?.amount ?? "0") - decimalValue(fee?.amount ?? "0")
    guard residual >= 0, decimalValue(tax.amount) > 0 || residual == 0 else {
        throw PortfolioIOError.invalid("Flatex: the foreign cash dividend has an unexplained net deduction.")
    }
    if let fx {
        guard decimalValue(try fx.dollars(tax.amount)) == residual else {
            throw PortfolioIOError.invalid("Flatex: the declared tax conversion does not reconcile with the foreign cash credit.")
        }
    }
    if let perShareFee = try finTechMoney(body, label: "Fremdgeb\\./Stück", required: false) {
        guard let fee, perShareFee.currency == net.currency,
              rounded(decimalValue(perShareFee.amount) * decimalValue(shares)) == decimalValue(fee.amount) else {
            throw PortfolioIOError.invalid("Flatex: the per-share foreign fee contradicts the total fee.")
        }
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?\(pdfNumber) [A-Z]{3})"
    let labels = "pro Stück|Bruttodividende|Bruttoaussch.ttung|Endbetrag|\\*+ *Einbeh\\. Steuer|Gez\\. (?:Quellenst\\.|Quellensteuer)|Fremdgeb\\./Stück|Gesamtgebühr|grundlage|Bemessungsgrundlage|Teilfreistellung|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer|steuerpflichtiger Ertrag|davon ausländische Erträge mit anrechenb\\. QSt|ausländische Erträge mit anrechenb\\. fikt\\. QSt|anrechenbare ausländische Quellensteuer\\*\\*|Anrechenbare Quellensteuer\\*\\* [0-9.,]+ % ="
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the foreign cash dividend.")
        }
    }
    let security = try importSecurity(&result, context, name: positions[0][1], isin: positions[0][2],
                                      wkn: positions[0][3], currency: gross.currency)
    guard security.currency == net.currency else {
        throw PortfolioIOError.invalid("Flatex: the existing foreign dividend security needs separate currency evidence.")
    }
    var units: [TransactionUnit] = []
    if let withholding { units.append(TransactionUnit(type: "TAX", amount: withholding.amount, currency: net.currency)) }
    if decimalValue(tax.amount) > 0 || fx != nil {
        units.append(TransactionUnit(type: "TAX", amount: decimalString(residual), currency: net.currency))
    }
    if let fee { units.append(TransactionUnit(type: "FEE", amount: fee.amount, currency: net.currency)) }
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: try importDate(dates[0][1]), amount: net.amount,
                                currency: net.currency, shares: shares, securityID: security.id, units: units, note: try finTechNote(text))
    result.transactions[result.transactions.count - 1].exDate = try importDate(exDates[0][1])
    if fx == nil, decimalValue(tax.amount) > 0 {
        result.warnings.append("The Flatex dividend has no printed exchange rate. Its " + tax.amount + " EUR withholding is represented by the reconciled "
                               + decimalString(residual) + " " + net.currency + " cash deduction.")
    }
}
