import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Independent PP 0.90.0 ComdirectPDFExtractor tax-treatment section implementation.
import Foundation
import PortfolioCore

func appendComdirectTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let compact = text.replacingOccurrences(of: "[ \\t_]+", with: "", options: .regularExpression)
    guard regexMatches(compact, "^SteuerlicheBehandlung:", options: .anchorsMatchLines).count == 1,
        regexFirst(text, "^(?:Dividenden|Ertrags|Zins)gutschrift|^(?:\\* )?Wertpapier(?:kauf|verkauf)", options: .anchorsMatchLines) == nil
    else { throw PortfolioIOError.invalid("Comdirect: einzelne Steuerbehandlung erwartet") }
    let position = try pdfMatch(text, "^(Stk\\.|[A-Z]{3})[ -]+([0-9.,]+) (.+?), WKN / ISIN: ([A-Z0-9]{6}) / ([A-Z]{2}[A-Z0-9]{9}[0-9])", "Steuer-Wertpapier")
    let day: String
    if let row = regexFirst(compact, "^SteuerlicheBehandlung:(?:Wertpapierkauf|Wertpapierverkauf|Verkauf).*vom(\(pdfDay))", options: .anchorsMatchLines) { day = row[1] }
    else if let row = regexFirst(compact, "^Die(?:Gutschrift|Belastung)erfolgtmitValuta(\(pdfDay))", options: .anchorsMatchLines) { day = row[1] }
    else { day = try pdfMatch(compact, "^SteuerlicheBehandlung:Vorabpauschale.*vom(\(pdfDay))", "Steuerdatum")[1] }
    let before = try pdfMatch(compact, "^ZuIhren(?:Gunsten|Lasten)vorSteuern:([A-Z]{3})-?([0-9.,]+)(?:([A-Z]{3})-?([0-9.,]+))?$", "Vorsteuerbetrag")
    let currency = before[3].isEmpty ? before[1] : before[3], beforeAmount = decimalValue(try pdfAmount(before[4].isEmpty ? before[2] : before[4]))
    let assessment = try pdfMatch(compact, "^Steuerbemessungsgrundlage(vorVerlustverrechnung|nachVerlustverrechnung)?(?:\\([0-9]+\\))*([A-Z]{3})(-?)([0-9.,]+)$", "Steuerbemessungsgrundlage")
    let amount: Decimal, type: String
    var taxGross: String?
    if let refund = regexFirst(compact, "^erstatteteSteuern(?:[A-Z]{3}-?[0-9.,]+)?([A-Z]{3})-?([0-9.,]+)$", options: .anchorsMatchLines) {
        guard refund[1] == currency else { throw PortfolioIOError.invalid("Comdirect-Steuererstattungswährung weicht ab") }
        type = "TAX_REFUND"; amount = decimalValue(try pdfAmount(refund[2]))
    } else {
        let row = try pdfMatch(compact, "^abgef.hrteSteuern([A-Z]{3})-?([0-9.,]+)(?:([A-Z]{3})-?([0-9.,]+))?$", "Abgeführte Steuern")
        guard (row[3].isEmpty ? row[1] : row[3]) == currency else { throw PortfolioIOError.invalid("Comdirect-Steuerwährung weicht ab") }
        let deducted = decimalValue(try pdfAmount(row[4].isEmpty ? row[2] : row[4]))
        var basis = decimalValue(try pdfAmount(assessment[4]))
        if assessment[2] != currency {
            guard !before[3].isEmpty, before[1] == assessment[2] else { throw PortfolioIOError.invalid("Unbelegte Comdirect-Steuerumrechnung") }
            let rate = decimalValue(try importNumber(pdfMatch(compact, "^UmrechnungenzumDevisenkurs([0-9.,]+)$", "Steuerumrechnung")[1], locale: "de", precision: 10))
            guard rate > 0 else { throw PortfolioIOError.invalid("Ungültiger Steuerwechselkurs") }; basis = rounded(basis * rounded(1 / rate, scale: 10))
        }
        if let credit = regexFirst(compact, "^\\(angerechneteausl.ndischeQuellensteuer:([A-Z]{3})([0-9.,]+)\\)$", options: .anchorsMatchLines) {
            let after = try pdfMatch(compact, "^ZuIhrenGunstennachSteuern:([A-Z]{3})-?([0-9.,]+)$", "Betrag nach Steuern")
            guard credit[1] == currency, after[1] == currency, assessment[2] == currency else { throw PortfolioIOError.invalid("Quellensteuerzuordnung in mehreren Währungen") }
            let total = deducted + decimalValue(try pdfAmount(credit[2])), documentDifference = basis - decimalValue(try pdfAmount(after[2]))
            if let investment = regexFirst(compact, "^Investment-Aussch.ttung([A-Z]{3})-?([0-9.,]+)$", options: .anchorsMatchLines) {
                guard investment[1] == currency else { throw PortfolioIOError.invalid("Investment-Ausschüttung in anderer Währung") }
                basis = max(basis, decimalValue(try pdfAmount(investment[2])))
            }
            var taxes = deducted == 0 && basis > beforeAmount ? basis - beforeAmount : total
            if documentDifference > total { taxes = documentDifference }
            amount = taxes; taxGross = decimalString(beforeAmount > 0 && basis > beforeAmount ? basis : beforeAmount)
        } else {
            let correction = beforeAmount > 0 && basis > beforeAmount && assessment[3] != "-" ? basis - beforeAmount : 0
            amount = deducted + correction
            if assessment[1] != "vorVerlustverrechnung" || correction > 0 { taxGross = decimalString(beforeAmount + correction) }
        }
        type = "TAXES"
    }
    guard amount > 0 else { throw PortfolioIOError.invalid("Comdirect-Nullsteuerbeleg: Original benötigt keine einzelne Buchung; mögliche Bruttokorrektur noch nicht zugeordnet") }
    let securityCurrency = position[1] == "Stk." ? currency : position[1]
    let security = try importSecurity(&result, context, name: position[3], isin: position[5], wkn: position[4], currency: securityCurrency)
    let shares = decimalString(decimalValue(try importNumber(position[2], locale: "de")) / (position[1] == "Stk." ? 1 : 100))
    try appendImportTransaction(&result, context, type: type, date: importDate(day), amount: decimalString(amount), currency: currency, shares: shares, securityID: security.id, note: "Comdirect · separate Steuerbehandlung")
    result.comdirect = BankTaxReconciliationMetadata(kind: .tax, primaryTransactionId: result.transactions[0].id, taxGrossAmount: taxGross)
    result.warnings.append("Separate Comdirect-Steuerbuchung: nur zusätzlich zur passenden Einzelabrechnung vor Steuern übernehmen, nicht neben einer bereits steuerbereinigten Buchung.")
}
