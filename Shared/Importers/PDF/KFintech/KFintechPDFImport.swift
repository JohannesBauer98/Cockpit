import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Fund positions and transaction order based on KFintechPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let kfintechDay = #"[0-9]{2}-[A-Za-z]{3}-[0-9]{4}"#
private let kfintechNumber = #"[0-9][0-9.,]*"#
private let kfintechMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

private enum KFintechBookingKind: CaseIterable {
    case purchase, creation, sale, switchOut, switchIn, payout

    var label: String {
        switch self {
        case .purchase: ".*(?:Purchase|S T P In|SIP Insure|Systematic Investment|Sys. Investment).*"
        case .creation: "Creation of units.*"
        case .sale: "(?:Redemption|Payment - Units Extinguished|S T P Out).*"
        case .switchOut: ".*Switch.Out.*"
        case .switchIn: ".*Switch.In.*"
        case .payout: ".*Payout.*"
        }
    }

    var linePattern: String {
        let n = kfintechNumber
        let prefix = "^(" + kfintechDay + ") (" + label + ") "
        switch self {
        case .purchase, .switchIn:
            return prefix + "(" + n + ") (" + n + ") " + n + " " + n + "$"
        case .creation:
            return prefix + "(" + n + ") " + n + "$"
        case .sale, .switchOut:
            return prefix + "\\((" + n + ")\\) \\((" + n + ")\\) " + n + " " + n + "$"
        case .payout:
            return prefix + "(" + n + ")$"
        }
    }

    var transactionType: String {
        switch self {
        case .purchase, .creation, .switchIn: "BUY"
        case .sale, .switchOut: "SELL"
        case .payout: "DIVIDENDS"
        }
    }

    var chargeLabel: String? {
        switch self {
        case .purchase, .switchIn: "Stamp Duty"
        case .switchOut: "STT Paid"
        case .payout: "TDS on Above"
        case .creation, .sale: nil
        }
    }
}

private struct KFintechFolio {
    let name: String?
    let isin: String?
    let end: Int
}

private struct KFintechCoverage {
    var knownLines: Set<Int> = []
    var missingISIN = 0
    var declined = 0
    var reversals = 0
    var legacyUnits = 0
    var consolidation = 0
    var detachedSTT = 0
    var reversalDates: Set<String> = []
    var redemptionDates: Set<String> = []

    var warnings: [String] {
        var result: [String] = []
        if missingISIN > 0 {
            result.append("\(missingISIN) Buchungen ohne eindeutige Folio-ISIN bleiben wie in PP unberücksichtigt.")
        }
        if declined > 0 {
            result.append("\(declined) als fehlgeschlagen bezeichnete Kaufversuche werden ausgelassen.")
        }
        if reversals > 0 {
            result.append("\(reversals) SIP-Kaufstornos werden wie in PP nicht gebucht. Gleiche die zugehörigen Käufe mit dem Originalkonto ab.")
        }
        if legacyUnits > 0 {
            result.append("\(legacyUnits) Zeilen zur Bestandseröffnung werden wie in PP mit dem symbolischen Betrag von 1 INR je Kauf erfasst.")
        }
        if consolidation == 1 {
            result.append("1 Bestandskonsolidierung ohne belegten Geldbetrag bleibt unberücksichtigt.")
        } else if consolidation > 1 {
            result.append("\(consolidation) Bestandskonsolidierungen ohne belegten Geldbetrag bleiben unberücksichtigt.")
        }
        if detachedSTT == 1 {
            result.append("1 nicht zu einem Fondswechsel zugeordnete STT-Zeile bleibt wie in PP unberücksichtigt.")
        } else if detachedSTT > 1 {
            result.append("\(detachedSTT) nicht zu einem Fondswechsel zugeordnete STT-Zeilen bleiben wie in PP unberücksichtigt.")
        }
        return result
    }
}

func isKFintechDocument(_ raw: String) -> Bool {
    raw.contains("Consolidated Account Statement") && raw.localizedCaseInsensitiveContains("KFINTECH")
}

func parseKFintechPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let source = "KFintech"
    do {
        guard isKFintechDocument(raw) else { throw kfintechError("KFintech-Sammelauszug nicht erkannt.") }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "INR" else {
            throw kfintechError("Wähle ein Verrechnungskonto in INR.")
        }
        let lines = raw.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        let folios = try kfintechFolios(lines)
        var preview = ImportPreview(source: source)
        var coverage = KFintechCoverage()
        var dates: [String: String] = [:]
        for kind in KFintechBookingKind.allCases {
            try kfintechAppend(kind, lines: lines, folios: folios, context: context,
                dates: &dates, coverage: &coverage, preview: &preview)
        }
        try kfintechCheckRemaining(lines, folios: folios, coverage: &coverage)
        guard !preview.transactions.isEmpty else { throw kfintechError("Der Auszug enthält keine unterstützten Buchungen.") }
        preview.warnings = coverage.warnings
        return preview
    } catch {
        var preview = ImportPreview(source: source)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func kfintechError(_ message: String) -> PortfolioIOError { .invalid("KFintech: " + message) }

private func kfintechFolios(_ lines: [String]) throws -> [Int: KFintechFolio] {
    let starts = lines.indices.filter { lines[$0].hasPrefix("Folio No: ") }
    guard !starts.isEmpty else { throw kfintechError("Folio-Abschnitte fehlen.") }
    var result: [Int: KFintechFolio] = [:]
    for (offset, start) in starts.enumerated() {
        let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
        var name: String?
        var isin: String?
        for index in start..<end {
            if name == nil, let title = regexFirst(lines[index], "^[A-Z0-9]*-(.+)$") {
                let withoutISIN = title[1].components(separatedBy: " - ISIN")[0]
                name = withoutISIN.components(separatedBy: "Registrar")[0].trimmingCharacters(in: .whitespaces)
            }
            if isin == nil, let fragment = regexFirst(lines[index], "^.* ISIN: ([A-Z0-9]+).*$") {
                var candidate = fragment[1]
                if candidate.count < 12, index + 1 < end,
                   let next = regexFirst(lines[index + 1], "^[A-Z0-9]+") {
                    candidate += next[0]
                }
                guard kfintechValidISIN(candidate) else { throw kfintechError("Eine Folio-ISIN ist ungültig.") }
                isin = candidate
            }
            if name != nil && isin != nil { break }
        }
        let folio = KFintechFolio(name: name, isin: isin, end: end)
        for index in start..<end { result[index] = folio }
    }
    return result
}

private func kfintechValidISIN(_ isin: String) -> Bool {
    guard regexFirst(isin, "^[A-Z]{2}[A-Z0-9]{9}[0-9]$") != nil else { return false }
    let digits = isin.utf8.flatMap { char -> [Int] in
        let value = Int(char)
        if (48...57).contains(value) { return [value - 48] }
        let letter = value - 55
        return [letter / 10, letter % 10]
    }
    let check = digits.reversed().enumerated().reduce(0) { total, pair in
        let digit = pair.element * (pair.offset.isMultiple(of: 2) ? 1 : 2)
        return total + digit / 10 + digit % 10
    }
    return check.isMultiple(of: 10)
}

private func kfintechDate(_ input: String, cache: inout [String: String]) throws -> String {
    if let stored = cache[input] { return stored }
    let parts = input.split(separator: "-")
    guard parts.count == 3, let month = kfintechMonths.firstIndex(of: String(parts[1])) else {
        throw kfintechError("Ein Buchungsdatum ist ungültig.")
    }
    let result = try importDate(String(parts[2]) + "-" + String(format: "%02d", month + 1) + "-" + String(parts[0]))
    cache[input] = result
    return result
}

private func kfintechAppend(
    _ kind: KFintechBookingKind, lines: [String], folios: [Int: KFintechFolio], context: ImportContext,
    dates: inout [String: String], coverage: inout KFintechCoverage, preview: inout ImportPreview
) throws {
    let startsPattern = "^" + kfintechDay + " .*" + kind.label + "$"
    let starts = lines.indices.filter { regexFirst(lines[$0], startsPattern) != nil }
    for (offset, index) in starts.enumerated() {
        try Task.checkCancellation()
        let line = lines[index]
        guard let row = regexFirst(line, kind.linePattern) else {
            if kind == .purchase && line.contains("Invalid Purchase-Credit Not Received") {
                coverage.declined += 1
            } else if kind == .purchase && line.contains("SIP Purchase") && line.contains("(Reversal"),
                      let folio = folios[index] {
                coverage.reversals += 1
                coverage.reversalDates.insert(kfintechKey(folio, rawDate: String(line.prefix(11))))
            } else {
                throw kfintechError("Eine erkannte Buchungsart hat ein unbekanntes Layout.")
            }
            coverage.knownLines.insert(index)
            continue
        }
        guard coverage.knownLines.insert(index).inserted else {
            throw kfintechError("Eine Auszugszeile passt zu mehreren Buchungsarten.")
        }
        guard let folio = folios[index] else { throw kfintechError("Eine Buchung steht außerhalb eines Folios.") }
        guard let isin = folio.isin else {
            coverage.missingISIN += 1
            continue
        }
        guard let name = folio.name, !name.isEmpty else { throw kfintechError("Ein Wertpapiername fehlt.") }

        let date = try kfintechDate(row[1], cache: &dates)
        let type = kind.transactionType
        let security = try importSecurity(&preview, context, name: name, isin: isin, currency: "INR")
        guard security.currency == "INR", security.isin == isin else {
            throw kfintechError("Die Wertpapierwährung oder ISIN widerspricht der vorhandenen Zuordnung.")
        }
        let shares: String
        var amount: Decimal
        switch kind {
        case .creation:
            amount = 1
            shares = try importNumber(row[3], locale: "en")
            coverage.legacyUnits += 1
        case .payout:
            amount = try kfintechAmount(row[3])
            shares = "0"
        default:
            amount = try kfintechAmount(row[3])
            shares = try importNumber(row[4], locale: "en")
        }
        guard amount > 0, type == "DIVIDENDS" || decimalValue(shares) > 0 else {
            throw kfintechError("Betrag oder Stückzahl ist ungültig.")
        }

        var units: [TransactionUnit] = []
        if let label = kind.chargeLabel {
            let next = offset + 1 < starts.count ? starts[offset + 1] : lines.count
            // PP scans up to nine subsequent lines, stopping at the next block of the same type.
            let end = min(index + 10, next, folio.end)
            let chargePattern = "^(" + kfintechDay + ") .*" + label + ".* (" + kfintechNumber + ")$"
            for candidate in (index + 1)..<end {
                guard let charge = regexFirst(lines[candidate], chargePattern) else { continue }
                let cost = try kfintechAmount(charge[2])
                if charge[1] == row[1], cost > 0 {
                    guard cost < amount, coverage.knownLines.insert(candidate).inserted else {
                        throw kfintechError("Steuer oder Gebühr ist zu hoch oder mehreren Buchungen zugeordnet.")
                    }
                    units.append(TransactionUnit(type: kind == .switchOut ? "FEE" : "TAX",
                        amount: decimalString(cost), currency: "INR"))
                    amount += type == "BUY" ? cost : -cost
                }
                break
            }
        }
        if kind == .sale {
            coverage.redemptionDates.insert(kfintechKey(folio, rawDate: row[1]))
        }
        let note = [.creation, .sale, .switchIn, .switchOut].contains(kind) ? row[2] : nil
        try appendImportTransaction(&preview, context, type: type, date: date, amount: decimalString(amount),
            currency: "INR", shares: shares, securityID: security.id, units: units, note: note)
    }
}

private func kfintechAmount(_ input: String) throws -> Decimal {
    decimalValue(try importNumber(input, locale: "en", precision: 2))
}

private func kfintechKey(_ folio: KFintechFolio, rawDate: String) -> String {
    "\(folio.end):\(rawDate)"
}

private func kfintechCheckRemaining(
    _ lines: [String], folios: [Int: KFintechFolio], coverage: inout KFintechCoverage
) throws {
    for index in lines.indices where !coverage.knownLines.contains(index) {
        guard let folio = folios[index],
              let row = regexFirst(lines[index], "^(" + kfintechDay + ") (.+)$") else { continue }
        let detail = row[2]
        let key = kfintechKey(folio, rawDate: row[1])
        if regexFirst(detail, "^To " + kfintechDay + "$") != nil { continue }
        if detail.hasPrefix("Consolidation In ") {
            coverage.consolidation += 1
            continue
        }
        if detail.contains("Stamp Duty"), coverage.reversalDates.contains(key),
           regexFirst(detail, "\\(" + kfintechNumber + "\\)$") != nil {
            // The original statements list tax reversals separately from the omitted SIP reversals.
            continue
        }
        if let charge = regexFirst(detail, "STT Paid.* (" + kfintechNumber + ")$"),
           coverage.redemptionDates.contains(key) {
            if try kfintechAmount(charge[1]) > 0 { coverage.detachedSTT += 1 }
            continue
        }
        if let charge = regexFirst(detail, "(?:Stamp Duty|TDS on Above).* (" + kfintechNumber + ")$"),
           try kfintechAmount(charge[1]) == 0 { continue }
        if regexFirst(detail, "(?:^| )\\(?" + kfintechNumber + "\\)?$") != nil {
            throw kfintechError("Der Auszug enthält eine unbekannte Geld- oder Bestandsbewegung.")
        }
    }
}
