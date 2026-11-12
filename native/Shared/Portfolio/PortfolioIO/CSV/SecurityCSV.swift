import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Bounded master-data import based on PP 0.90.0 CSVSecurityExtractor.
import Foundation
import PortfolioCore

public struct SecurityCSVMapping: Sendable {
    public var columns: [String: String]
    public var delimiter: Character?
    public var decimalSeparator: Character?
    /// Local calendar day for undated prices; nil means the current local day.
    public var today: String?
    public init(columns: [String: String] = [:], delimiter: Character? = nil, decimalSeparator: Character? = nil, today: String? = nil) {
        self.columns = columns; self.delimiter = delimiter; self.decimalSeparator = decimalSeparator; self.today = today
    }
}
public struct SecurityCSVUpdate: Sendable {
    public let before: Security
    public let after: Security
}
public struct SecurityCSVPreview: Sendable {
    public var created: [Security] = []
    public var updates: [SecurityCSVUpdate] = []
    public var errors: [String] = []
    public var warnings: [String] = []
    public init() {}
}

/// Creates a reviewable, non-mutating snapshot. The caller must verify the document
/// revision and every `before` value before committing the whole result atomically.
public func parseSecurityCSV(_ text: String, document: PortfolioDocument, mapping: SecurityCSVMapping = .init()) -> SecurityCSVPreview {
    var result = SecurityCSVPreview()
    do {
        let first = text.components(separatedBy: .newlines).first ?? ""
        let delimiter = mapping.delimiter ?? (first.contains(";") ? ";" : first.contains("\t") ? "\t" : ",")
        var rows = try readCSV(text, delimiter: delimiter)
        guard rows.count > 1 else { throw PortfolioIOError.invalid("CSV enthält keine Wertpapierzeilen") }
        let headers = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard Set(headers).count == headers.count else { throw PortfolioIOError.invalid("Doppelte Spaltenüberschrift") }
        var fields = ["isin":"ISIN", "wkn":"WKN", "ticker":"Ticker-Symbol", "name":"Wertpapiername", "currency":"Währung", "note":"Notiz", "date":"Kursdatum", "quote":"Kurs"]
        let definitions = (document.securityAttributeDefinitions ?? []).filter { $0.target == "name.abuchen.portfolio.model.Security" }
        guard Set(definitions.map(\.id)).count == definitions.count else { throw PortfolioIOError.invalid("Doppelte Attribut-ID") }
        let allowedKeys = Set(fields.keys).union(definitions.map { "attribute:" + $0.id })
        guard Set(mapping.columns.keys).isSubset(of: allowedKeys) else { throw PortfolioIOError.invalid("CSV-Spaltenzuordnung enthält unbekannte oder entfernte Felder") }
        for definition in definitions where !definition.name.isEmpty { fields["attribute:" + definition.id] = definition.name }
        fields.merge(mapping.columns) { _, new in new }
        guard ["isin", "wkn", "ticker", "name"].contains(where: { headers.contains(fields[$0]!) }) else { throw PortfolioIOError.invalid("Eine Wertpapierkennung oder der Name ist erforderlich") }
        let mapped = fields.values.filter { headers.contains($0) }
        guard Set(mapped).count == mapped.count else { throw PortfolioIOError.invalid("Eine CSV-Spalte ist mehrfach zugeordnet") }
        func get(_ row: [String], _ key: String) -> String { guard let column = fields[key], let index = headers.firstIndex(of: column), row.indices.contains(index) else { return "" }; return row[index].trimmingCharacters(in: .whitespacesAndNewlines) }
        let locale = mapping.decimalSeparator == "," ? "de" : mapping.decimalSeparator == "." ? "en" : "auto"
        let localFormatter = DateFormatter(); localFormatter.locale = Locale(identifier: "en_US_POSIX"); localFormatter.dateFormat = "yyyy-MM-dd"
        let today = mapping.today ?? localFormatter.string(from: Date())
        var working = document.securities
        guard !working.contains(where: { $0.id.isEmpty }), Set(working.map(\.id)).count == working.count else { throw PortfolioIOError.invalid("Wertpapier-IDs sind doppelt oder fehlen") }
        let originals = Dictionary(uniqueKeysWithValues: document.securities.map { ($0.id, $0) })
        var createdIds = Set<String>()
        var changedNotes: [String:String] = [:]
        var importedPrices: [String:String] = [:]
        var changedAttributes: [String: SecurityAttributeValue] = [:]
        for (index, row) in rows.enumerated() {
            do {
                guard row.count == headers.count else { throw PortfolioIOError.invalid("Falsche Spaltenanzahl") }
                let mappedHeaders = Set(fields.values)
                for (column, header) in headers.enumerated() where !mappedHeaders.contains(header) && !row[column].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw PortfolioIOError.invalid("Gefüllte Spalte „\(header)“ ist nicht zugeordnet oder wird nicht unterstützt")
                }
                var attributes: [String:SecurityAttributeValue] = [:]
                for definition in definitions {
                    let raw = get(row, "attribute:" + definition.id)
                    guard !raw.isEmpty else { continue }
                    if definition.kind == "date" {
                        guard raw.count == 10, !raw.contains("T") else { throw PortfolioIOError.invalid("Attribut „\(definition.name)“ benötigt ein Datum") }
                        attributes[definition.id] = SecurityAttributeValue(kind: "date", date: String(try importDate(raw).prefix(10)))
                    } else if definition.kind == "limit" {
                        guard let m = regexFirst(raw, "^(>=|<=|>|<)\\s*([0-9.,]+)$") else { throw PortfolioIOError.invalid("Ungültiges Kurslimit „\(definition.name)“") }
                        let value = try importNumber(m[2], locale: "de", precision: 8)
                        guard decimalValue(value) >= 0, Int64(try scaledInteger(value, exponent: 8)) != nil else { throw PortfolioIOError.invalid("Kurslimit außerhalb des gültigen Bereichs") }
                        let op = [">=":"GREATER_OR_EQUAL", "<=":"SMALLER_OR_EQUAL", ">":"GREATER", "<":"SMALLER"][m[1]]!
                        attributes[definition.id] = SecurityAttributeValue(kind: "limit", limit: value, relationalOperator: op)
                    } else { throw PortfolioIOError.invalid("Attribut „\(definition.name)“ wird noch nicht unterstützt") }
                }
                let isin = get(row,"isin"), wkn = get(row,"wkn"), ticker = get(row,"ticker"), name = get(row,"name"), note = get(row,"note")
                guard !isin.isEmpty || !wkn.isEmpty || !ticker.isEmpty || !name.isEmpty else { throw PortfolioIOError.invalid("Wertpapierkennung oder Name fehlt") }
                let code = get(row,"currency").isEmpty ? document.baseCurrency : get(row,"currency")
                guard csvFXCurrencies.contains(code) else { throw PortfolioIOError.invalid("Unbekannte Wertpapierwährung") }
                let price: Price?
                if !get(row,"quote").isEmpty {
                    let quote = try importNumber(get(row,"quote"),locale:locale,precision:8)
                    guard decimalValue(quote) >= 0 else { throw PortfolioIOError.invalid("Negativer Kurs wird nicht unterstützt") }
                    let day = get(row,"date").isEmpty ? today : get(row,"date")
                    price = Price(date:String(try importDate(day).prefix(10)),value:quote)
                } else { price = nil }
                let context = ImportContext(accountId:"",baseCurrency:document.baseCurrency,existingSecurities:working)
                var candidate = ImportPreview(source:"CSV")
                var security = try importSecurity(&candidate,context,name:name,isin:isin,wkn:wkn.isEmpty ? nil : wkn,ticker:ticker,currency:code)
                let isNew = !candidate.securities.isEmpty
                if isNew {
                    if name.isEmpty { security.name = "Importiertes Wertpapier: " + (isin.isEmpty ? (ticker.isEmpty ? wkn : ticker) : isin) }
                    security.feed = ticker.isEmpty ? nil : "YAHOO"
                    security.note = note.isEmpty ? nil : note
                } else if !note.isEmpty && !createdIds.contains(security.id) && note != originals[security.id]?.note {
                    if let prior = changedNotes[security.id], prior != note { throw PortfolioIOError.invalid("Widersprüchliche Notizen für \(security.name)") }
                    changedNotes[security.id] = note
                    security.note = note
                }
                if isNew || !createdIds.contains(security.id) {
                    for (id, incoming) in attributes {
                        let previous = originals[security.id]?.typedAttributes?[id]
                        var value = incoming
                        value.sourcePath = previous?.sourcePath
                        let equivalent = previous.map { $0.kind == value.kind && $0.date == value.date && $0.limit == value.limit && $0.relationalOperator == value.relationalOperator } ?? false
                        if !isNew && !equivalent {
                            let key = security.id + "|" + id
                            if let prior = changedAttributes[key], prior != value { throw PortfolioIOError.invalid("Widersprüchliche Werte für Attribut „\(id)“") }
                            changedAttributes[key] = value
                        }
                        if !equivalent { var typed = security.typedAttributes ?? [:]; typed[id] = value; security.typedAttributes = typed }
                    }
                }
                if let price {
                    let key = security.id + "|" + price.date
                    if let previous = importedPrices[key], previous != price.value { throw PortfolioIOError.invalid("Widersprüchliche Kurse am \(price.date)") }
                    importedPrices[key] = price.value
                    security.prices.removeAll { $0.date == price.date }; security.prices.append(price); security.prices.sort { $0.date < $1.date }
                }
                if isNew { createdIds.insert(security.id); working.append(security) }
                else if let at = working.firstIndex(where: { $0.id == security.id }) { working[at] = security }
            } catch { result.errors.append("Zeile \(index + 2): \(error.localizedDescription)") }
        }
        result.created = working.filter { createdIds.contains($0.id) }
        result.updates = working.compactMap { security in guard let old = originals[security.id], old != security else { return nil }; return SecurityCSVUpdate(before: old, after: security) }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}
