import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Explicit Postbank document boundaries from PP0.90.0 PostbankPDFExtractor's Block.
import Foundation
import PortfolioCore

func parsePostbankPDF(_ source: String, context: ImportContext) -> ImportPreview {
    let lines = source.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
    let starts = lines.indices.filter { regexFirst(lines[$0], "^Postbank(?! - ).*$") != nil }
    guard starts.count > 1, regexFirst(source, "(?:Wertpapier Abrechnung|Abrechnung: (?:Kauf|Zeichnung) von Wertpapieren)") != nil else {
        return parsePostbankSinglePDF(source, context: context)
    }
    var result = ImportPreview(source: "Postbank"), shared = context
    let prefix = lines[..<starts[0]].joined(separator: "\n")
    guard regexFirst(prefix, "^(?:Wertpapier Abrechnung|Abrechnung:|Ausmachender Betrag|Nominale Wertpapierbezeichnung)", options: .anchorsMatchLines) == nil else {
        result.errors = ["Postbank: Handelsfragment vor dem ersten Bankabsender; keine Teilübernahme."]; return result
    }
    var known = Set(context.existingSecurities.map(\.id))
    for index in starts.indices {
        if Task.isCancelled { result.errors = ["Postbank-Einlesen abgebrochen."]; break }
        let end = index + 1 < starts.count ? starts[index + 1] : lines.count
        let text = lines[starts[index]..<end].joined(separator: "\n")
        let headings = regexMatches(text, "^(?:Wertpapier Abrechnung (?:Kauf|Verkauf(?:-Festpreisgesch.ft)?|Ausgabe Investmentfonds|R.cknahme Investmentfonds)|Abrechnung: (?:Kauf|Zeichnung) von Wertpapieren)$", options: .anchorsMatchLines)
        guard headings.count == 1 else {
            result.errors = ["Postbank-Teilbeleg \(index + 1): genau eine vollständige Handelsabrechnung erwartet; keine Teilübernahme."]; break
        }
        let preview = parsePostbankSinglePDF(text, context: shared)
        guard preview.errors.isEmpty else {
            result.errors = preview.errors.map { "Postbank-Teilbeleg \(index + 1): " + $0 }; break
        }
        for security in preview.securities where known.insert(security.id).inserted {
            shared.existingSecurities.append(security); result.securities.append(security)
        }
        result.transactions += preview.transactions; result.warnings += preview.warnings
    }
    if !result.errors.isEmpty { result.transactions = []; result.securities = []; result.warnings = [] }
    return result
}
