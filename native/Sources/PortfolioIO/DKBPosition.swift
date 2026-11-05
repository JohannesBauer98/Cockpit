// SPDX-License-Identifier: EPL-1.0
// Position/date alternatives from PP 0.90.0 DkbPDFExtractor.
import Foundation

func dkbPosition(_ text: String, isin: String) throws -> (shares: String, name: String, nominalCurrency: String?) {
    if let row = regexFirst(text, "^(St.ck|[A-Z]{3}) (\(pdfNumber)) (.+?) \(isin) \\([A-Z0-9]+\\)$", options: .anchorsMatchLines) {
        let bond = !row[1].hasPrefix("St")
        return (decimalString(decimalValue(try importNumber(row[2], locale: "de")) / (bond ? 100 : 1)), row[3], bond ? row[1] : nil)
    }
    let row = try pdfMatch(text, "^St.ck (\(pdfNumber)) ([^\\n]+)\\n(?:[^\\n]*\\n){0,2}\(isin) \\([A-Z0-9]+\\)$", "Mehrzeilige Wertpapierposition")
    return (try importNumber(row[1], locale: "de"), row[2], nil)
}

func dkbTradeDate(_ text: String) throws -> String {
    if let execution = regexFirst(text, "^Schlusstag(?:/-Zeit)? (\(pdfDay))(?: ([0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?", options: .anchorsMatchLines) {
        return try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
    }
    if let booking = regexFirst(text, "^Den (?:Gegenwert|Betrag) buchen wir mit Valuta (\(pdfDay))", options: .anchorsMatchLines) { return try importDate(booking[1]) }
    return try importDate(pdfMatch(text, "^F.lligkeitstag (\(pdfDay))", "Fälligkeitstag")[1])
}
