import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Two-holder tax sections: PP 0.90.0 PostbankPDFExtractor jointAccount/tax sections.
import Foundation
import PortfolioCore

func validatePostbankJointIncome(_ text: String) throws {
    guard regexMatches(text, "^(?:Aussch.ttung Investmentfonds|Zinsgutschrift)$", options: .anchorsMatchLines).count == 1 else {
        throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: nur einzeln ausgewiesene Ausschüttung/Zinsen geprüft")
    }
    let lines = text.components(separatedBy: "\n")
    let starts = lines.indices.filter { lines[$0].hasPrefix("Anteilige Berechnungsgrundlage") }
    guard starts.count == 2 else { throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: genau zwei Steueranteile erwartet") }
    let totals = regexMatches(text, "^Berechnungsgrundlage f.r die Kapitalertragsteuer (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard totals.count == 1 else { throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: Gesamtbemessungsgrundlage nicht eindeutig") }
    let total = decimalValue(try pdfAmount(totals[0][1])), currency = totals[0][2]
    var names = Set<String>(), bases = Decimal.zero
    for index in starts.indices {
        guard let share = regexFirst(lines[starts[index]], "^Anteilige Berechnungsgrundlage f.r (.+) \\((\(pdfNumber)) %\\) entspricht (\(pdfNumber)) ([A-Z]{3})$"),
              names.insert(share[1]).inserted, try importNumber(share[2], locale: "de") == "50", share[4] == currency else {
            throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: zwei eindeutige 50-Prozent-Anteile in gleicher Währung erwartet")
        }
        let basis = decimalValue(try pdfAmount(share[3])); bases += basis
        guard basis * 2 == total else { throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: Anteil passt nicht zur Gesamtbemessungsgrundlage") }
        let end = index + 1 < starts.count ? starts[index + 1] : lines.count
        let section = lines[(starts[index] + 1)..<end].joined(separator: "\n")
        let capital = regexMatches(section, "^Kapitalertrags?steuer (\(pdfNumber)) ?% auf (\(pdfNumber)) ([A-Z]{3}) (\(pdfNumber))- ([A-Z]{3})$", options: .anchorsMatchLines)
        let solidarity = regexMatches(section, "^Solidarit.tszuschlag (\(pdfNumber)) ?% auf (\(pdfNumber)) ([A-Z]{3}) (\(pdfNumber))- ([A-Z]{3})$", options: .anchorsMatchLines)
        guard capital.count == 1, solidarity.count == 1,
              regexFirst(section, "^(?:Kirchensteuer|Einbehaltene Quellensteuer)", options: .anchorsMatchLines) == nil else {
            throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: genau eine KapSt-/Soli-Zeile je Anteil erwartet; weitere Steuerarten noch offen")
        }
        let cap = capital[0], sol = solidarity[0]
        let capAmount = decimalValue(try pdfAmount(cap[4])), solAmount = decimalValue(try pdfAmount(sol[4]))
        guard cap[3] == currency, cap[5] == currency, sol[3] == currency, sol[5] == currency,
              decimalValue(try pdfAmount(cap[2])) == basis, decimalValue(try pdfAmount(sol[2])) == capAmount,
              rounded(basis * decimalValue(try importNumber(cap[1], locale: "de")) / 100) == capAmount,
              rounded(capAmount * decimalValue(try importNumber(sol[1], locale: "de")) / 100) == solAmount else {
            throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: Steuerbasis, Währung oder Steuerberechnung widersprüchlich")
        }
    }
    guard bases == total else { throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: Steueranteile summieren sich nicht zur Gesamtbasis") }
    // Reject unassigned tax rows outside the two explicit holder sections.
    let prefix = lines[..<starts[0]].joined(separator: "\n")
    guard regexFirst(prefix, "^(?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) ", options: .anchorsMatchLines) == nil else {
        throw PortfolioIOError.invalid("Postbank-Gemeinschaftskonto: Steuerzeile ohne Halterzuordnung")
    }
}
