import ImportKit
// SPDX-License-Identifier: EPL-1.0
// XML aliases and value scales: PP 0.90.0 AttributeType, Attributes, LimitPrice, ClientFactory.
import Foundation
import PortfolioCore

private let securityAttributeTarget = "name.abuchen.portfolio.model.Security"
private let limitOperators = Set(["GREATER_OR_EQUAL", "SMALLER_OR_EQUAL", "GREATER", "SMALLER"])

func parseSecurityAttributeDefinitions(_ root: XMLNodeModel) throws -> [SecurityAttributeDefinition]? {
    var seen = Set<String>()
    let result = try (root.child("settings")?.child("attributeTypes")?.all("attribute-type") ?? []).filter { $0.value("target") == securityAttributeTarget }.map { node in
        let id = try required(node.value("id"), "Attribut-ID")
        guard seen.insert(id).inserted else { throw PortfolioIOError.invalid("Doppelte Wertpapierattribut-ID: \(id)") }
        let kind = node.value("type") == "java.time.LocalDate" ? "date" : node.value("type") == "name.abuchen.portfolio.model.LimitPrice" ? "limit" : "other"
        return SecurityAttributeDefinition(id: id, name: node.value("name") ?? "", kind: kind, target: securityAttributeTarget, sourcePath: node.path)
    }
    return result.isEmpty ? nil : result
}

func parseSecurityAttributeValues(_ node: XMLNodeModel, definitions: [SecurityAttributeDefinition]?) throws -> [String: SecurityAttributeValue]? {
    let types = Dictionary(uniqueKeysWithValues: (definitions ?? []).map { ($0.id, $0.kind) })
    var result: [String: SecurityAttributeValue] = [:]
    for entry in node.child("attributes")?.child("map")?.all("entry") ?? [] {
        guard entry.children.count == 2, entry.children[0].name == "string" else { throw PortfolioIOError.invalid("Ungültige Wertpapierattribut-Zuordnung") }
        let id = entry.children[0].text, value = entry.children[1], kind = types[id] ?? "other"
        guard result[id] == nil else { throw PortfolioIOError.invalid("Doppelter Wertpapierattribut-Wert: \(id)") }
        if value.name == "null" { result[id] = SecurityAttributeValue(kind: "other", sourcePath: entry.path); continue }
        switch kind {
        case "date":
            guard value.name == "java.time.LocalDate", value.text.count == 10 else { throw PortfolioIOError.invalid("Ungültiges Datumsattribut") }
            _ = try importDate(value.text)
            result[id] = SecurityAttributeValue(kind: kind, date: value.text, sourcePath: entry.path)
        case "limit":
            guard value.name == "limitPrice", let op = value.value("operator"), limitOperators.contains(op), let raw = value.value("value"), raw.range(of: "^[0-9]+$", options: .regularExpression) != nil, Int64(raw) != nil else { throw PortfolioIOError.invalid("Ungültiges Kurslimit-Attribut") }
            result[id] = SecurityAttributeValue(kind: kind, limit: try scaled(raw, exponent: -8), relationalOperator: op, sourcePath: entry.path)
        default: result[id] = SecurityAttributeValue(kind: "other", sourcePath: entry.path)
        }
    }
    return result.isEmpty ? nil : result
}

func exportSecurityAttributes(_ document: PortfolioDocument, original: PortfolioDocument, root: XMLNodeModel, securities: [String: XMLNodeModel]) throws {
    let definitions = document.securityAttributeDefinitions ?? [], oldDefinitions = original.securityAttributeDefinitions ?? []
    guard Set(definitions.map(\.id)).count == definitions.count else { throw PortfolioIOError.invalid("Doppelte Wertpapierattribut-ID") }
    let oldTypes = Dictionary(uniqueKeysWithValues: oldDefinitions.map { ($0.id, $0) })
    let types = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    if definitions != oldDefinitions {
        let list = root.container("settings").container("attributeTypes")
        let old = Dictionary(list.all("attribute-type").filter { $0.value("target") == securityAttributeTarget }.compactMap { node in node.value("id").map { ($0, node) } }, uniquingKeysWith: { first, _ in first })
        list.children.removeAll { $0.name == "attribute-type" && $0.value("target") == securityAttributeTarget && types[$0.value("id") ?? ""] == nil }
        for definition in definitions {
            guard !definition.id.isEmpty, definition.target == securityAttributeTarget, ["date", "limit", "other"].contains(definition.kind) else { throw PortfolioIOError.invalid("Nicht unterstützte Wertpapierattribut-Definition") }
            if let previous = oldTypes[definition.id] { guard previous.kind == definition.kind else { throw PortfolioIOError.invalid("Attributtyp-Änderung benötigt eine explizite Wertkonvertierung") } }
            else { guard definition.kind != "other" else { throw PortfolioIOError.invalid("Neue unbekannte Attributtypen können noch nicht exportiert werden") } }
            let node = old[definition.id] ?? list.add("attribute-type")
            node.set("id", definition.id); node.set("name", definition.name); node.set("target", definition.target)
            if old[definition.id] == nil {
                node.set("columnLabel", definition.name)
                node.set("type", definition.kind == "date" ? "java.time.LocalDate" : "name.abuchen.portfolio.model.LimitPrice")
                node.set("converterClass", "name.abuchen.portfolio.model.AttributeType$" + (definition.kind == "date" ? "DateConverter" : "LimitPriceConverter"))
            }
        }
    }
    for security in document.securities {
        let values = security.typedAttributes ?? [:], oldValues = original.securities.first(where: { $0.id == security.id })?.typedAttributes ?? [:]
        for (id, value) in values where value.kind != "other" { guard types[id]?.kind == value.kind else { throw PortfolioIOError.invalid("Attributwert ohne passende Definition: \(id)") } }
        guard values != oldValues else { continue }
        guard let parent = securities[security.id] else { throw PortfolioIOError.invalid("Wertpapier für Attribute fehlt") }
        let map = parent.container("attributes").container("map")
        let old = Dictionary(map.all("entry").compactMap { node in node.children.first?.name == "string" ? (node.children[0].text, node) : nil }, uniquingKeysWith: { first, _ in first })
        map.children.removeAll { $0.name == "entry" && $0.children.first?.name == "string" && values[$0.children[0].text] == nil }
        for (id, value) in values {
            if value.kind == "other" { guard value == oldValues[id] else { throw PortfolioIOError.invalid("Unbekannter Attributwert kann nur unverändert erhalten werden") }; continue }
            let entry = old[id] ?? map.add("entry")
            if entry.children.isEmpty { entry.add("string").text = id }
            entry.children.removeAll { $0.name == "null" }
            switch value.kind {
            case "date":
                guard let date = value.date, date.count == 10, value.limit == nil, value.relationalOperator == nil else { throw PortfolioIOError.invalid("Ungültiges Datumsattribut") }; _ = try importDate(date)
                let child = entry.child("java.time.LocalDate") ?? entry.add("java.time.LocalDate"); child.text = date
            case "limit":
                guard let limit = value.limit, decimalValue(limit) >= 0, let op = value.relationalOperator, limitOperators.contains(op), value.date == nil else { throw PortfolioIOError.invalid("Ungültiges Kurslimit") }
                let scaledLimit = try scaledInteger(limit, exponent: 8)
                guard Int64(scaledLimit) != nil else { throw PortfolioIOError.invalid("Kurslimit überschreitet den PP-Long-Wertebereich") }
                let child = entry.child("limitPrice") ?? entry.add("limitPrice"); child.set("operator", op); child.set("value", scaledLimit)
            default: throw PortfolioIOError.invalid("Nicht unterstützter Attributtyp")
            }
        }
    }
}
